import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';
import 'package:path/path.dart' as p;

import '../../../../helpers/filesystem_tool_test_context.dart';

void main() {
  late FilesystemToolTestContext context;

  setUp(() async {
    context = await FilesystemToolTestContext.create();
  });

  tearDown(() async {
    await context.dispose();
  });

  group('create_file', () {
    test('creates a new file, optionally creating parents', () async {
      final result = await context.runApproved('create_file', {
        'path': 'notes/a.txt',
        'content': 'hello',
        'create_parents': true,
      });

      expect(result.toJson(), {
        'path': 'notes/a.txt',
        'size_bytes': 5,
        'created': true,
        'overwritten': false,
      });
      expect(await context.fileSystem.readText('notes/a.txt'), 'hello');
    });

    test('refuses to replace an existing file without overwrite', () async {
      await context.fileSystem.writeText('a.txt', 'old');
      await expectLater(
        context.runApproved('create_file', {'path': 'a.txt', 'content': 'new'}),
        throwsA(isA<ToolExecutionException>()),
      );
      expect(await context.fileSystem.readText('a.txt'), 'old');
    });

    test('snapshots an overwritten file so the task can roll back', () async {
      await context.fileSystem.writeText('a.txt', 'old');

      final result = await context.runApproved('create_file', {
        'path': 'a.txt',
        'content': 'new',
        'overwrite': true,
      });
      expect(result.toJson()['overwritten'], isTrue);
      expect(await context.fileSystem.readText('a.txt'), 'new');
      expect(
        await context.database.fileSnapshotDao.getForTask(context.taskId),
        hasLength(1),
      );

      await context.snapshots.rollbackTask(context.taskId);
      expect(await context.fileSystem.readText('a.txt'), 'old');
    });

    test('fails for missing parents and directory targets', () async {
      await expectLater(
        context.runApproved('create_file', {
          'path': 'missing/a.txt',
          'content': 'x',
        }),
        throwsA(isA<ToolExecutionException>()),
      );

      await context.fileSystem.createDirectory('folder');
      await expectLater(
        context.runApproved('create_file', {
          'path': 'folder',
          'content': 'x',
          'overwrite': true,
        }),
        throwsA(isA<ToolExecutionException>()),
      );
    });

    test('requires approval because it writes to the workspace', () async {
      await expectLater(
        context.run('create_file', {'path': 'a.txt', 'content': 'x'}),
        throwsA(isA<ToolPermissionException>()),
      );
    });
  });

  group('edit_file', () {
    test('replaces all literal occurrences when requested', () async {
      await context.fileSystem.writeText('a.txt', 'one two two');

      final result = await context.runApproved('edit_file', {
        'path': 'a.txt',
        'old_text': 'two',
        'new_text': 'three',
        'replace_all': true,
      });

      expect(result.toJson()['replacements'], 2);
      expect(await context.fileSystem.readText('a.txt'), 'one three three');
    });

    test('refuses ambiguous replacements unless replace_all is set', () async {
      await context.fileSystem.writeText('a.txt', 'x x');
      await expectLater(
        context.runApproved('edit_file', {
          'path': 'a.txt',
          'old_text': 'x',
          'new_text': 'y',
        }),
        throwsA(isA<ToolExecutionException>()),
      );
      expect(await context.fileSystem.readText('a.txt'), 'x x');
    });

    test('reports missing text and count mismatches', () async {
      await context.fileSystem.writeText('a.txt', 'hello');
      await expectLater(
        context.runApproved('edit_file', {
          'path': 'a.txt',
          'old_text': 'missing',
          'new_text': 'x',
        }),
        throwsA(isA<ToolExecutionException>()),
      );
      await expectLater(
        context.runApproved('edit_file', {
          'path': 'a.txt',
          'old_text': 'hello',
          'new_text': 'x',
          'expected_replacements': 2,
        }),
        throwsA(isA<ToolExecutionException>()),
      );
    });

    test('restores the original after a rollback', () async {
      await context.fileSystem.writeText('a.txt', 'original');
      await context.runApproved('edit_file', {
        'path': 'a.txt',
        'old_text': 'original',
        'new_text': 'edited',
      });
      expect(await context.fileSystem.readText('a.txt'), 'edited');

      await context.snapshots.rollbackTask(context.taskId);
      expect(await context.fileSystem.readText('a.txt'), 'original');
    });

    test('validates empty search text and missing files', () async {
      await expectLater(
        context.runApproved('edit_file', {
          'path': 'a.txt',
          'old_text': '',
          'new_text': 'x',
        }),
        throwsA(isA<ToolValidationException>()),
      );

      await expectLater(
        context.runApproved('edit_file', {
          'path': 'missing.txt',
          'old_text': 'a',
          'new_text': 'b',
        }),
        throwsA(isA<ToolExecutionException>()),
      );
    });
  });

  group('organize_files', () {
    test('moves a file into a new directory', () async {
      await context.fileSystem.writeText('a.txt', 'A');
      await context.runApproved('organize_files', {
        'operation': 'move',
        'source': 'a.txt',
        'destination': 'folder/a.txt',
        'create_parents': true,
      });
      expect(await context.fileSystem.exists('a.txt'), isFalse);
      expect(await context.fileSystem.readText('folder/a.txt'), 'A');
    });

    test('copies files and protects existing destinations', () async {
      await context.fileSystem.writeText('source.txt', 'source');
      await context.runApproved('organize_files', {
        'operation': 'copy',
        'source': 'source.txt',
        'destination': 'copy.txt',
      });
      expect(await context.fileSystem.readText('source.txt'), 'source');
      expect(await context.fileSystem.readText('copy.txt'), 'source');

      await expectLater(
        context.runApproved('organize_files', {
          'operation': 'copy',
          'source': 'source.txt',
          'destination': 'copy.txt',
        }),
        throwsA(isA<ToolExecutionException>()),
      );
    });

    test(
      'overwrites when allowed and restores both files on rollback',
      () async {
        await context.fileSystem.writeText('source.txt', 'new source');
        await context.fileSystem.writeText('target.txt', 'old target');

        await context.runApproved('organize_files', {
          'operation': 'move',
          'source': 'source.txt',
          'destination': 'target.txt',
          'overwrite': true,
        });
        expect(await context.fileSystem.exists('source.txt'), isFalse);
        expect(await context.fileSystem.readText('target.txt'), 'new source');

        await context.snapshots.rollbackTask(context.taskId);
        expect(await context.fileSystem.readText('source.txt'), 'new source');
        expect(await context.fileSystem.readText('target.txt'), 'old target');
      },
    );

    test('renames files and validates new names', () async {
      await context.fileSystem.writeText('a.txt', 'content');
      await context.runApproved('organize_files', {
        'operation': 'rename',
        'path': 'a.txt',
        'new_name': 'b.txt',
      });
      expect(await context.fileSystem.exists('a.txt'), isFalse);
      expect(await context.fileSystem.readText('b.txt'), 'content');

      await expectLater(
        context.runApproved('organize_files', {
          'operation': 'rename',
          'path': 'b.txt',
          'new_name': '../escape.txt',
        }),
        throwsA(isA<ToolExecutionException>()),
      );
    });

    test('creates nested directories', () async {
      await context.runApproved('organize_files', {
        'operation': 'create_directory',
        'path': 'one/two',
      });
      expect((await context.fileSystem.stat('one/two')).isDirectory, isTrue);
    });

    test('deletes files and directories with snapshots', () async {
      await context.fileSystem.writeText('delete.txt', 'content');
      await context.runApproved('organize_files', {
        'operation': 'delete',
        'path': 'delete.txt',
      });
      expect(await context.fileSystem.exists('delete.txt'), isFalse);
      await context.snapshots.rollbackTask(context.taskId);
      expect(await context.fileSystem.readText('delete.txt'), 'content');

      await context.fileSystem.writeText('dir/a.txt', 'a', createParents: true);
      await context.fileSystem.writeText('dir/b.txt', 'b');
      await expectLater(
        context.runApproved('organize_files', {
          'operation': 'delete',
          'path': 'dir',
        }),
        throwsA(isA<ToolExecutionException>()),
      );
      await context.runApproved('organize_files', {
        'operation': 'delete',
        'path': 'dir',
        'recursive': true,
      });
      expect(await context.fileSystem.exists('dir'), isFalse);
    });

    test('restores empty directories after deletion', () async {
      await context.runApproved('organize_files', {
        'operation': 'create_directory',
        'path': 'empty',
      });
      await context.runApproved('organize_files', {
        'operation': 'delete',
        'path': 'empty',
      });
      expect(await context.fileSystem.exists('empty'), isFalse);

      await context.snapshots.rollbackTask(context.taskId);
      expect((await context.fileSystem.stat('empty')).isDirectory, isTrue);
    });

    test('restores nested directories and files after deletion', () async {
      await context.fileSystem.createDirectory('tree/empty/nested');
      await context.fileSystem.writeText(
        'tree/nested/file.txt',
        'content',
        createParents: true,
      );

      await context.runApproved('organize_files', {
        'operation': 'delete',
        'path': 'tree',
        'recursive': true,
      });
      expect(await context.fileSystem.exists('tree'), isFalse);

      await context.snapshots.rollbackTask(context.taskId);

      expect(
        (await context.fileSystem.stat('tree/empty/nested')).isDirectory,
        isTrue,
      );
      expect(
        await context.fileSystem.readText('tree/nested/file.txt'),
        'content',
      );
    });

    test('restores symbolic links after deletion', () async {
      await context.fileSystem.writeText('target.txt', 'content');
      await context.fileSystem.createSymlink('link.txt', 'target.txt');

      await context.runApproved('organize_files', {
        'operation': 'delete',
        'path': 'link.txt',
      });
      expect(await context.fileSystem.exists('link.txt'), isFalse);

      await context.snapshots.rollbackTask(context.taskId);

      expect((await context.fileSystem.stat('link.txt')).isSymlink, isTrue);
      expect(await context.fileSystem.readSymlink('link.txt'), 'target.txt');
      expect(await context.fileSystem.readText('link.txt'), 'content');
    });

    test('rejects root operations and unsupported operations', () async {
      await expectLater(
        context.runApproved('organize_files', {
          'operation': 'delete',
          'path': '.',
        }),
        throwsA(isA<ToolExecutionException>()),
      );
      await expectLater(
        context.runApproved('organize_files', {
          'operation': 'move',
          'source': '.',
          'destination': 'x',
        }),
        throwsA(isA<ToolExecutionException>()),
      );
      await expectLater(
        context.runApproved('organize_files', {
          'operation': 'explode',
          'path': 'x',
        }),
        throwsA(isA<ToolValidationException>()),
      );
    });

    test('accepts valid move arguments', () async {
      await context.fileSystem.writeText('move-source.txt', 'move');
      await context.runApproved('organize_files', {
        'operation': 'move',
        'source': 'move-source.txt',
        'destination': 'move-destination.txt',
        'create_parents': true,
      });
      expect(await context.fileSystem.readText('move-destination.txt'), 'move');
    });

    test('rejects move arguments missing source or destination', () async {
      await expectLater(
        context.runApproved('organize_files', {
          'operation': 'move',
          'destination': 'move-destination.txt',
        }),
        throwsA(isA<ToolValidationException>()),
      );
      await expectLater(
        context.runApproved('organize_files', {
          'operation': 'move',
          'source': 'move-source.txt',
        }),
        throwsA(isA<ToolValidationException>()),
      );
    });

    test('accepts valid copy arguments', () async {
      await context.fileSystem.writeText('copy-source.txt', 'copy');
      await context.runApproved('organize_files', {
        'operation': 'copy',
        'source': 'copy-source.txt',
        'destination': 'copy-destination.txt',
      });
      expect(await context.fileSystem.readText('copy-destination.txt'), 'copy');
    });

    test('rejects copy arguments missing source or destination', () async {
      await expectLater(
        context.runApproved('organize_files', {
          'operation': 'copy',
          'destination': 'copy-destination.txt',
        }),
        throwsA(isA<ToolValidationException>()),
      );
      await expectLater(
        context.runApproved('organize_files', {
          'operation': 'copy',
          'source': 'copy-source.txt',
        }),
        throwsA(isA<ToolValidationException>()),
      );
    });

    test('accepts valid rename arguments', () async {
      await context.fileSystem.writeText('rename-source.txt', 'rename');
      await context.runApproved('organize_files', {
        'operation': 'rename',
        'path': 'rename-source.txt',
        'new_name': 'rename-destination.txt',
      });
      expect(await context.fileSystem.exists('rename-source.txt'), isFalse);
      expect(
        await context.fileSystem.readText('rename-destination.txt'),
        'rename',
      );
    });

    test('rejects rename arguments missing path or new_name', () async {
      await expectLater(
        context.runApproved('organize_files', {
          'operation': 'rename',
          'new_name': 'new-name.txt',
        }),
        throwsA(isA<ToolValidationException>()),
      );
      await expectLater(
        context.runApproved('organize_files', {
          'operation': 'rename',
          'path': 'rename-source.txt',
        }),
        throwsA(isA<ToolValidationException>()),
      );
    });

    test('accepts valid create_directory arguments', () async {
      await context.runApproved('organize_files', {
        'operation': 'create_directory',
        'path': 'created-dir',
      });
      expect(
        (await context.fileSystem.stat('created-dir')).isDirectory,
        isTrue,
      );
    });

    test('rejects create_directory arguments missing path', () async {
      await expectLater(
        context.runApproved('organize_files', {
          'operation': 'create_directory',
        }),
        throwsA(isA<ToolValidationException>()),
      );
    });

    test('accepts valid delete arguments', () async {
      await context.fileSystem.writeText('delete-source.txt', 'delete');
      await context.runApproved('organize_files', {
        'operation': 'delete',
        'path': 'delete-source.txt',
      });
      expect(await context.fileSystem.exists('delete-source.txt'), isFalse);
    });

    test('rejects delete arguments missing path', () async {
      await expectLater(
        context.runApproved('organize_files', {'operation': 'delete'}),
        throwsA(isA<ToolValidationException>()),
      );
    });

    test('requires approval for destructive operations', () async {
      await context.fileSystem.writeText('a.txt', 'x');
      await expectLater(
        context.run('organize_files', {'operation': 'delete', 'path': 'a.txt'}),
        throwsA(isA<ToolPermissionException>()),
      );
      expect(await context.fileSystem.exists('a.txt'), isTrue);
    });
  });

  group('symlink protection', () {
    test('create_file refuses to write through a link', () async {
      await context.fileSystem.writeText('real.txt', 'original');
      await context.fileSystem.createSymlink('link.txt', 'real.txt');

      await expectLater(
        context.runApproved('create_file', {
          'path': 'link.txt',
          'content': 'clobbered',
          'overwrite': true,
        }),
        throwsA(
          isA<ToolExecutionException>().having(
            (error) => error.message,
            'message',
            contains('symbolic link'),
          ),
        ),
      );

      expect(await context.fileSystem.readText('real.txt'), 'original');
      expect(await context.fileSystem.readSymlink('link.txt'), 'real.txt');
      expect(
        await context.database.fileSnapshotDao.getForTask(context.taskId),
        isEmpty,
      );
    });

    test('edit_file refuses to write through a link', () async {
      await context.fileSystem.writeText('real.txt', 'original');
      await context.fileSystem.createSymlink('link.txt', 'real.txt');

      await expectLater(
        context.runApproved('edit_file', {
          'path': 'link.txt',
          'old_text': 'original',
          'new_text': 'edited',
        }),
        throwsA(
          isA<ToolExecutionException>().having(
            (error) => error.message,
            'message',
            contains('symbolic link'),
          ),
        ),
      );

      expect(await context.fileSystem.readText('real.txt'), 'original');
      expect(await context.fileSystem.readSymlink('link.txt'), 'real.txt');
      expect(
        await context.database.fileSnapshotDao.getForTask(context.taskId),
        isEmpty,
      );
    });

    test('move refuses a link source', () async {
      await context.fileSystem.writeText('real.txt', 'content');
      await context.fileSystem.createSymlink('link.txt', 'real.txt');

      await expectLater(
        context.runApproved('organize_files', {
          'operation': 'move',
          'source': 'link.txt',
          'destination': 'moved.txt',
        }),
        throwsA(isA<ToolExecutionException>()),
      );

      expect(await context.fileSystem.exists('moved.txt'), isFalse);
      expect(await context.fileSystem.readSymlink('link.txt'), 'real.txt');
      expect(await context.fileSystem.readText('real.txt'), 'content');
      expect(
        await context.database.fileSnapshotDao.getForTask(context.taskId),
        isEmpty,
      );
    });

    test('move refuses to land on a link destination', () async {
      await context.fileSystem.writeText('source.txt', 'source');
      await context.fileSystem.writeText('target.txt', 'target');
      await context.fileSystem.createSymlink('dest.txt', 'target.txt');

      await expectLater(
        context.runApproved('organize_files', {
          'operation': 'move',
          'source': 'source.txt',
          'destination': 'dest.txt',
          'overwrite': true,
        }),
        throwsA(isA<ToolExecutionException>()),
      );

      expect(await context.fileSystem.exists('source.txt'), isTrue);
      expect(await context.fileSystem.readSymlink('dest.txt'), 'target.txt');
      expect(await context.fileSystem.readText('target.txt'), 'target');
      expect(
        await context.database.fileSnapshotDao.getForTask(context.taskId),
        isEmpty,
      );
    });

    test('copy refuses link sources and destinations', () async {
      await context.fileSystem.writeText('real.txt', 'content');
      await context.fileSystem.writeText('other.txt', 'other');
      await context.fileSystem.createSymlink('source-link.txt', 'real.txt');
      await context.fileSystem.createSymlink('dest-link.txt', 'other.txt');

      await expectLater(
        context.runApproved('organize_files', {
          'operation': 'copy',
          'source': 'source-link.txt',
          'destination': 'copy.txt',
        }),
        throwsA(isA<ToolExecutionException>()),
      );
      await expectLater(
        context.runApproved('organize_files', {
          'operation': 'copy',
          'source': 'real.txt',
          'destination': 'dest-link.txt',
          'overwrite': true,
        }),
        throwsA(isA<ToolExecutionException>()),
      );

      expect(await context.fileSystem.exists('copy.txt'), isFalse);
      expect(await context.fileSystem.readText('other.txt'), 'other');
      expect(
        await context.fileSystem.readSymlink('dest-link.txt'),
        'other.txt',
      );
      expect(
        await context.database.fileSnapshotDao.getForTask(context.taskId),
        isEmpty,
      );
    });

    test(
      'delete refuses paths behind an outside link but removes the link',
      () async {
        final outside = await Directory.systemTemp.createTemp(
          'latentspace_tools_outside_',
        );
        addTearDown(() async {
          if (await outside.exists()) {
            await outside.delete(recursive: true);
          }
        });
        final outsideFile = File(p.join(outside.path, 'secret.txt'));
        await outsideFile.writeAsString('secret');
        await Link(p.join(context.root.path, 'out')).create(outside.path);

        await expectLater(
          context.runApproved('organize_files', {
            'operation': 'delete',
            'path': 'out/secret.txt',
          }),
          throwsA(isA<ToolExecutionException>()),
        );
        expect(await outsideFile.readAsString(), 'secret');

        await context.runApproved('organize_files', {
          'operation': 'delete',
          'path': 'out',
        });
        expect(await context.fileSystem.exists('out'), isFalse);
        expect(await outsideFile.readAsString(), 'secret');
      },
    );
  });
}
