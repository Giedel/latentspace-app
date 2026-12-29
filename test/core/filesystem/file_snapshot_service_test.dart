import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/workspace_repository.dart';
import 'package:latentspace/core/filesystem/file_snapshot_service.dart';
import 'package:latentspace/core/filesystem/snapshot_storage.dart';
import 'package:latentspace/core/filesystem/temp_directory_file_system.dart';
import 'package:path/path.dart' as p;

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late Directory root;
  late Directory snapshotDirectory;
  late TempDirectoryFileSystem fileSystem;
  late DirectorySnapshotStorage storage;
  late FileSnapshotService snapshots;
  late String taskId;
  late String workspaceId;
  var idCounter = 0;
  var clock = DateTime.utc(2026, 1, 1);

  setUp(() async {
    database = createTestDatabase();
    root = await Directory.systemTemp.createTemp('latentspace_snapshot_root_');
    snapshotDirectory = await Directory.systemTemp.createTemp(
      'latentspace_snapshots_',
    );
    fileSystem = await TempDirectoryFileSystem.open(root);
    storage = await DirectorySnapshotStorage.open(snapshotDirectory);

    idCounter = 0;
    clock = DateTime.utc(2026, 1, 1);
    snapshots = FileSnapshotService(
      fileSystem: fileSystem,
      storage: storage,
      dao: database.fileSnapshotDao,
      idGenerator: () => 'snapshot-${++idCounter}',
      clock: () {
        final value = clock;
        clock = clock.add(const Duration(seconds: 1));
        return value;
      },
    );

    final workspace = await WorkspaceRepository(database.workspaceDao)
        .add(name: 'Workspace', rootUri: 'content://tree/workspace');
    workspaceId = workspace.id;
    final task = await AgentTaskRepository(database.agentTaskDao)
        .create(userRequest: 'Edit files', workspaceId: workspaceId);
    taskId = task.id;
  });

  tearDown(() async {
    await database.close();
    for (final directory in [root, snapshotDirectory]) {
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    }
  });

  group('capture', () {
    test('stores bytes, checksum, and a database row', () async {
      await fileSystem.writeText(
        'notes/a.txt',
        'original',
        createParents: true,
      );

      final snapshot = await snapshots.capture(
        taskId: taskId,
        workspaceId: workspaceId,
        toolCallId: 'call-1',
        path: 'notes/a.txt',
      );

      expect(snapshot.id, 'snapshot-1');
      expect(snapshot.taskId, taskId);
      expect(snapshot.workspaceId, workspaceId);
      expect(snapshot.toolCallId, 'call-1');
      expect(snapshot.originalPath, 'notes/a.txt');
      expect(snapshot.checksum, isNotNull);
      expect(snapshot.restoredAt, isNull);
      expect(await File(snapshot.snapshotPath).readAsString(), 'original');
      expect(await database.fileSnapshotDao.findById(snapshot.id), isNotNull);
    });

    test('rejects missing files and directories', () async {
      expect(
        () => snapshots.capture(taskId: taskId, path: 'missing.txt'),
        throwsA(isA<FileSnapshotException>()),
      );

      await fileSystem.createDirectory('folder');
      expect(
        () => snapshots.capture(taskId: taskId, path: 'folder'),
        throwsA(isA<FileSnapshotException>()),
      );
    });

    test('enforces the snapshot size limit', () async {
      await fileSystem.writeText('big.txt', 'too large');
      final limited = FileSnapshotService(
        fileSystem: fileSystem,
        storage: storage,
        dao: database.fileSnapshotDao,
        maxSnapshotBytes: 3,
      );
      expect(
        () => limited.capture(taskId: taskId, path: 'big.txt'),
        throwsA(isA<FileSnapshotException>()),
      );
    });

    test('emits an unsigned 16-digit FNV-1a checksum', () async {
      await fileSystem.writeBytes('empty.bin', const []);
      final empty = await snapshots.capture(taskId: taskId, path: 'empty.bin');
      expect(empty.checksum, 'cbf29ce484222325');

      await fileSystem.writeBytes('one.bin', const [0x61]);
      final one = await snapshots.capture(taskId: taskId, path: 'one.bin');
      expect(one.checksum, 'af63dc4c8601ec8c');

      expect(empty.checksum, matches(RegExp(r'^[0-9a-f]{16}$')));
    });

    test('rejects unknown snapshot kinds', () async {
      await fileSystem.writeText('a.txt', 'x');
      await expectLater(
        snapshots.capture(taskId: taskId, path: 'a.txt', kind: 'blob'),
        throwsA(
          isA<FileSnapshotException>().having(
            (error) => error.message,
            'message',
            contains('Unknown snapshot kind'),
          ),
        ),
      );
      expect(await database.fileSnapshotDao.getForTask(taskId), isEmpty);
    });

    test(
      'validates directory and symlink kinds against the real entry',
      () async {
        await fileSystem.writeText('file.txt', 'x');
        await expectLater(
          snapshots.capture(
            taskId: taskId,
            path: 'file.txt',
            kind: 'directory',
          ),
          throwsA(isA<FileSnapshotException>()),
        );

        await fileSystem.createDirectory('dir');
        await expectLater(
          snapshots.capture(taskId: taskId, path: 'dir', kind: 'symlink'),
          throwsA(isA<FileSnapshotException>()),
        );

        await expectLater(
          snapshots.capture(taskId: taskId, path: 'missing', kind: 'symlink'),
          throwsA(isA<FileSnapshotException>()),
        );

        expect(await database.fileSnapshotDao.getForTask(taskId), isEmpty);
      },
    );
  });

  group('rollback', () {
    test('restores original content and marks the snapshot', () async {
      await fileSystem.writeText('a.txt', 'original');
      final snapshot = await snapshots.capture(taskId: taskId, path: 'a.txt');

      await fileSystem.writeText('a.txt', 'changed');
      await snapshots.rollback(snapshot.id);

      expect(await fileSystem.readText('a.txt'), 'original');
      final updated = await database.fileSnapshotDao.findById(snapshot.id);
      expect(updated?.restoredAt, isNotNull);
    });

    test('rejects unknown, already restored, and corrupt snapshots', () async {
      expect(
        () => snapshots.rollback('missing'),
        throwsA(isA<FileSnapshotException>()),
      );

      await fileSystem.writeText('a.txt', 'original');
      final snapshot = await snapshots.capture(taskId: taskId, path: 'a.txt');
      await snapshots.rollback(snapshot.id);
      expect(
        () => snapshots.rollback(snapshot.id),
        throwsA(isA<FileSnapshotException>()),
      );

      await fileSystem.writeText('b.txt', 'original');
      final corrupt = await snapshots.capture(taskId: taskId, path: 'b.txt');
      await File(corrupt.snapshotPath).writeAsString('tampered');
      expect(
        () => snapshots.rollback(corrupt.id),
        throwsA(isA<FileSnapshotException>()),
      );
    });

    test(
      'rolls back a task to the original state across multiple edits',
      () async {
        await fileSystem.writeText('a.txt', 'v0');
        await snapshots.capture(taskId: taskId, path: 'a.txt');

        await fileSystem.writeText('a.txt', 'v1');
        await snapshots.capture(taskId: taskId, path: 'a.txt');

        await fileSystem.writeText('a.txt', 'v2');

        final restored = await snapshots.rollbackTask(taskId);
        expect(restored, 2);
        expect(await fileSystem.readText('a.txt'), 'v0');
        expect(
          await database.fileSnapshotDao.getUnrestoredForTask(taskId),
          isEmpty,
        );
      },
    );

    test('rollbackTask is a no-op when there are no snapshots', () async {
      expect(await snapshots.rollbackTask(taskId), 0);
    });

    test('restores an empty directory', () async {
      await fileSystem.createDirectory('empty/nested');
      final snapshot = await snapshots.capture(
        taskId: taskId,
        path: 'empty/nested',
        kind: 'directory',
      );

      await fileSystem.delete('empty', recursive: true);
      await snapshots.rollback(snapshot.id);

      expect((await fileSystem.stat('empty/nested')).isDirectory, isTrue);
    });

    test('restores a symbolic link and its target', () async {
      await fileSystem.writeText('target.txt', 'content');
      await fileSystem.createSymlink('link.txt', 'target.txt');
      final snapshot = await snapshots.capture(
        taskId: taskId,
        path: 'link.txt',
        kind: 'symlink',
      );

      await fileSystem.delete('link.txt');
      await snapshots.rollback(snapshot.id);

      expect((await fileSystem.stat('link.txt')).isSymlink, isTrue);
      expect(await fileSystem.readSymlink('link.txt'), 'target.txt');
      expect(await fileSystem.readText('link.txt'), 'content');
    });

    test('continues restoring after one snapshot fails', () async {
      await fileSystem.writeText('a.txt', 'original-a');
      await snapshots.capture(taskId: taskId, path: 'a.txt');
      await fileSystem.writeText('b.txt', 'original-b');
      final corrupt = await snapshots.capture(taskId: taskId, path: 'b.txt');

      await fileSystem.writeText('a.txt', 'changed-a');
      await fileSystem.writeText('b.txt', 'changed-b');
      await File(corrupt.snapshotPath).writeAsString('tampered');

      await expectLater(
        snapshots.rollbackTask(taskId),
        throwsA(isA<FileSnapshotException>()),
      );

      expect(await fileSystem.readText('a.txt'), 'original-a');
      expect(await fileSystem.readText('b.txt'), 'changed-b');
      expect(
        (await database.fileSnapshotDao.findById(corrupt.id))?.restoredAt,
        isNull,
      );
    });

    test('does not write outside the workspace during rollback', () async {
      final outsideDirectory = await Directory.systemTemp.createTemp(
        'latentspace_outside_',
      );
      addTearDown(() async {
        if (await outsideDirectory.exists()) {
          await outsideDirectory.delete(recursive: true);
        }
      });
      final outsideFile = File(p.join(outsideDirectory.path, 'outside.txt'));
      await outsideFile.writeAsString('outside');

      await fileSystem.writeText('safe.txt', 'safe');
      final safe = await snapshots.capture(taskId: taskId, path: 'safe.txt');
      await database.fileSnapshotDao.insertSnapshot(
        FileSnapshotsCompanion.insert(
          id: 'malicious',
          taskId: taskId,
          originalPath: p.relative(outsideFile.path, from: root.path),
          snapshotPath: safe.snapshotPath,
          createdAt: DateTime.utc(2026, 1, 1),
        ),
      );

      await expectLater(
        snapshots.rollbackTask(taskId),
        throwsA(isA<FileSnapshotException>()),
      );

      expect(await outsideFile.readAsString(), 'outside');
    });
  });

  group('restore conflicts', () {
    test('restores file bytes over a conflicting symlink without touching its '
        'target', () async {
      await fileSystem.writeText('a.txt', 'original');
      final snapshot = await snapshots.capture(taskId: taskId, path: 'a.txt');

      await fileSystem.delete('a.txt');
      await fileSystem.writeText('b.txt', 'b-content');
      await fileSystem.createSymlink('a.txt', 'b.txt');

      await snapshots.rollback(snapshot.id);

      expect((await fileSystem.stat('a.txt')).isFile, isTrue);
      expect(await fileSystem.readText('a.txt'), 'original');
      expect(await fileSystem.readText('b.txt'), 'b-content');
    });

    test(
      'restores nested symbolic links before their parent directories',
      () async {
        await fileSystem.writeText('outside-target.txt', 'outside');
        await fileSystem.createDirectory('tree/sub');
        await fileSystem.createSymlink(
          'tree/sub/alias',
          '../../outside-target.txt',
        );

        await snapshots.capture(
          taskId: taskId,
          path: 'tree',
          kind: 'directory',
        );
        await snapshots.capture(
          taskId: taskId,
          path: 'tree/sub',
          kind: 'directory',
        );
        await snapshots.capture(
          taskId: taskId,
          path: 'tree/sub/alias',
          kind: 'symlink',
        );

        await fileSystem.delete('tree', recursive: true);

        expect(await snapshots.rollbackTask(taskId), 3);

        expect((await fileSystem.stat('tree')).isDirectory, isTrue);
        expect((await fileSystem.stat('tree/sub')).isDirectory, isTrue);
        expect((await fileSystem.stat('tree/sub/alias')).isSymlink, isTrue);
        expect(
          await fileSystem.readSymlink('tree/sub/alias'),
          '../../outside-target.txt',
        );
        expect(await fileSystem.readText('tree/sub/alias'), 'outside');
      },
    );

    test(
      'restores a symbolic link over a directory that replaced it',
      () async {
        await fileSystem.writeText('real.txt', 'content');
        await fileSystem.createSymlink('link.txt', 'real.txt');
        final snapshot = await snapshots.capture(
          taskId: taskId,
          path: 'link.txt',
          kind: 'symlink',
        );

        await fileSystem.delete('link.txt');
        await fileSystem.createDirectory('link.txt');
        await fileSystem.writeText('link.txt/inner.txt', 'inner');

        await snapshots.rollback(snapshot.id);

        expect((await fileSystem.stat('link.txt')).isSymlink, isTrue);
        expect(await fileSystem.readSymlink('link.txt'), 'real.txt');
        expect(await fileSystem.exists('link.txt/inner.txt'), isFalse);
        expect(await fileSystem.readText('real.txt'), 'content');
      },
    );

    test('restoring a link over a directory never follows links inside that '
        'directory', () async {
      final outsideDirectory = await Directory.systemTemp.createTemp(
        'latentspace_restore_link_outside_',
      );
      addTearDown(() async {
        if (await outsideDirectory.exists()) {
          await outsideDirectory.delete(recursive: true);
        }
      });
      final outsideSecret = File(p.join(outsideDirectory.path, 'secret.txt'));
      await outsideSecret.writeAsString('secret');

      await fileSystem.writeText('real.txt', 'content');
      await fileSystem.createSymlink('link.txt', 'real.txt');
      final snapshot = await snapshots.capture(
        taskId: taskId,
        path: 'link.txt',
        kind: 'symlink',
      );

      await fileSystem.delete('link.txt');
      await fileSystem.createDirectory('link.txt');
      await fileSystem.writeText('link.txt/inner.txt', 'inner');
      await Link(p.join(root.path, 'link.txt', 'out'))
          .create(outsideDirectory.path);

      await snapshots.rollback(snapshot.id);

      expect((await fileSystem.stat('link.txt')).isSymlink, isTrue);
      expect(await fileSystem.readSymlink('link.txt'), 'real.txt');
      expect(await outsideSecret.readAsString(), 'secret');
    });

    test('refuses to restore a directory over a file', () async {
      await fileSystem.createDirectory('dir');
      final snapshot = await snapshots.capture(
        taskId: taskId,
        path: 'dir',
        kind: 'directory',
      );
      await fileSystem.delete('dir', recursive: true);
      await fileSystem.writeText('dir', 'now a file');

      await expectLater(
        snapshots.rollback(snapshot.id),
        throwsA(isA<FileSnapshotException>()),
      );

      expect(await fileSystem.readText('dir'), 'now a file');
      expect(
        (await database.fileSnapshotDao.findById(snapshot.id))?.restoredAt,
        isNull,
      );
    });

    test(
      'rejects unknown snapshot kinds without touching the workspace',
      () async {
        await fileSystem.writeText('a.txt', 'current');
        final source = await snapshots.capture(taskId: taskId, path: 'a.txt');
        await database.fileSnapshotDao.insertSnapshot(
          FileSnapshotsCompanion.insert(
            id: 'weird-snapshot',
            taskId: taskId,
            kind: Value('weird'),
            originalPath: 'a.txt',
            snapshotPath: source.snapshotPath,
            createdAt: DateTime.utc(2026, 1, 3),
          ),
        );

        await expectLater(
          snapshots.rollbackTask(taskId),
          throwsA(
            isA<FileSnapshotException>().having(
              (error) => error.message,
              'message',
              contains('Unknown snapshot kind'),
            ),
          ),
        );

        expect(await fileSystem.readText('a.txt'), 'current');
        expect(
          (await database.fileSnapshotDao.findById('weird-snapshot'))
              ?.restoredAt,
          isNull,
        );
      },
    );

    test('verifies the checksum before touching the workspace', () async {
      await fileSystem.writeText('a.txt', 'original');
      final snapshot = await snapshots.capture(taskId: taskId, path: 'a.txt');

      await fileSystem.delete('a.txt');
      await fileSystem.writeText('b.txt', 'b-content');
      await fileSystem.createSymlink('a.txt', 'b.txt');
      await File(snapshot.snapshotPath).writeAsString('tampered');

      await expectLater(
        snapshots.rollback(snapshot.id),
        throwsA(isA<FileSnapshotException>()),
      );

      expect((await fileSystem.stat('a.txt')).isSymlink, isTrue);
      expect(await fileSystem.readText('b.txt'), 'b-content');
    });
  });

  group('ordering and documented rollback limits', () {
    test(
      'orders snapshots with identical timestamps by creation order',
      () async {
        final createdAt = DateTime.utc(2026, 1, 1);
        for (final id in ['z-snapshot', 'a-snapshot']) {
          await database.fileSnapshotDao.insertSnapshot(
            FileSnapshotsCompanion.insert(
              id: id,
              taskId: taskId,
              originalPath: '$id.txt',
              snapshotPath: '/tmp/$id',
              createdAt: createdAt,
            ),
          );
        }

        final unrestored = await database.fileSnapshotDao.getUnrestoredForTask(
          taskId,
        );
        expect(unrestored.map((snapshot) => snapshot.id), [
          'z-snapshot',
          'a-snapshot',
        ]);

        final all = await database.fileSnapshotDao.getForTask(taskId);
        expect(all.map((snapshot) => snapshot.id), [
          'z-snapshot',
          'a-snapshot',
        ]);
      },
    );

    test(
      'rollbackTask restores true original content when timestamps match and '
      'IDs are random-looking',
      () async {
        final ids = [
          'f47ac10b-58cc-4372-a567-0e02b2c3d479',
          '123e4567-e89b-12d3-a456-426614174000',
        ];
        var nextId = 0;
        final sameTimestampSnapshots = FileSnapshotService(
          fileSystem: fileSystem,
          storage: storage,
          dao: database.fileSnapshotDao,
          idGenerator: () => ids[nextId++],
          clock: () => DateTime.utc(2026, 1, 1),
        );

        await fileSystem.writeText('doc.txt', 'original');
        final first = await sameTimestampSnapshots.capture(
          taskId: taskId,
          path: 'doc.txt',
        );

        await fileSystem.writeText('doc.txt', 'changed');
        final second = await sameTimestampSnapshots.capture(
          taskId: taskId,
          path: 'doc.txt',
        );

        await fileSystem.writeText('doc.txt', 'final');

        final restoredCount = await sameTimestampSnapshots.rollbackTask(taskId);

        expect(restoredCount, 2);
        expect(await fileSystem.readText('doc.txt'), 'original');

        final firstRow = await database.fileSnapshotDao.findById(first.id);
        final secondRow = await database.fileSnapshotDao.findById(second.id);
        expect(firstRow?.restoredAt, isNotNull);
        expect(secondRow?.restoredAt, isNotNull);
        expect(firstRow!.creationOrder, lessThan(secondRow!.creationOrder));
      },
    );

    test('rollbackTask preserves creation order after VACUUM', () async {
      final ids = [
        'f47ac10b-58cc-4372-a567-0e02b2c3d479',
        '123e4567-e89b-12d3-a456-426614174000',
      ];
      var nextId = 0;
      final sameTimestampSnapshots = FileSnapshotService(
        fileSystem: fileSystem,
        storage: storage,
        dao: database.fileSnapshotDao,
        idGenerator: () => ids[nextId++],
        clock: () => DateTime.utc(2026, 1, 1),
      );

      await fileSystem.writeText('doc.txt', 'original');
      await sameTimestampSnapshots.capture(taskId: taskId, path: 'doc.txt');

      await fileSystem.writeText('doc.txt', 'changed');
      await sameTimestampSnapshots.capture(taskId: taskId, path: 'doc.txt');

      await fileSystem.writeText('doc.txt', 'final');

      await database.customStatement('VACUUM');

      final restoredCount = await sameTimestampSnapshots.rollbackTask(taskId);
      expect(restoredCount, 2);
      expect(await fileSystem.readText('doc.txt'), 'original');
    });

    test(
      'restores prior content but leaves files created during the task',
      () async {
        await fileSystem.writeText('a.txt', 'original');
        final snapshot = await snapshots.capture(taskId: taskId, path: 'a.txt');

        await fileSystem.writeText('a.txt', 'changed');
        await fileSystem.writeText('new.txt', 'created during task');

        await snapshots.rollback(snapshot.id);

        expect(await fileSystem.readText('a.txt'), 'original');
        expect(await fileSystem.readText('new.txt'), 'created during task');
      },
    );
  });

  group('restoreSnapshotForReversal', () {
    test(
      'restores again after a snapshot was already marked restored',
      () async {
        await fileSystem.writeText('a.txt', 'original');
        final snapshot = await snapshots.capture(taskId: taskId, path: 'a.txt');

        await snapshots.rollback(snapshot.id);
        expect(await fileSystem.readText('a.txt'), 'original');
        expect(
          (await database.fileSnapshotDao.findById(snapshot.id))!.restoredAt,
          isNotNull,
        );

        await fileSystem.writeText('a.txt', 'changed again');
        final stored = (await database.fileSnapshotDao.findById(snapshot.id))!;

        await expectLater(
          snapshots.rollback(snapshot.id),
          throwsA(isA<FileSnapshotException>()),
        );

        await snapshots.restoreSnapshotForReversal(stored);
        expect(await fileSystem.readText('a.txt'), 'original');
      },
    );

    test('still verifies the stored checksum', () async {
      await fileSystem.writeText('a.txt', 'original');
      final snapshot = await snapshots.capture(taskId: taskId, path: 'a.txt');
      await File(snapshot.snapshotPath).writeAsString('tampered');

      await expectLater(
        snapshots.restoreSnapshotForReversal(snapshot),
        throwsA(isA<FileSnapshotException>()),
      );
      expect(await fileSystem.readText('a.txt'), 'original');
    });
  });
}
