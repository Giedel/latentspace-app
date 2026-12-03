import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/filesystem/sandbox_file_system.dart';
import 'package:latentspace/core/filesystem/temp_directory_file_system.dart';
import 'package:latentspace/core/filesystem/workspace_path.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;
  late Directory outside;
  late TempDirectoryFileSystem fileSystem;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('latentspace_fs_root_');
    outside = await Directory.systemTemp.createTemp('latentspace_fs_outside_');
    fileSystem = await TempDirectoryFileSystem.open(root);
  });

  tearDown(() async {
    for (final directory in [root, outside]) {
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    }
  });

  group('basic operations', () {
    test('writes, reads, stats, and lists files', () async {
      await fileSystem.writeText(
        'notes/a.txt',
        'hello',
        createParents: true,
      );

      expect(await fileSystem.exists('notes/a.txt'), isTrue);
      expect(await fileSystem.readText('notes/a.txt'), 'hello');

      final stat = await fileSystem.stat('notes/a.txt');
      expect(stat.relativePath, 'notes/a.txt');
      expect(stat.name, 'a.txt');
      expect(stat.isFile, isTrue);
      expect(stat.sizeBytes, 5);

      final entries = await fileSystem.list(WorkspacePath.root, recursive: true);
      expect(
        entries.map((entry) => entry.relativePath),
        containsAll(['notes', 'notes/a.txt']),
      );
      expect(
        (await fileSystem.stat('notes')).isDirectory,
        isTrue,
      );
    });

    test('creates directories and lists only direct children when asked',
        () async {
      await fileSystem.createDirectory('a/b');
      await fileSystem.writeText('a/b/file.txt', 'x');

      final direct = await fileSystem.list('a');
      expect(direct.map((entry) => entry.relativePath), ['a/b']);

      final recursive = await fileSystem.list('a', recursive: true);
      expect(
        recursive.map((entry) => entry.relativePath),
        ['a/b', 'a/b/file.txt'],
      );
    });

    test('moves files and directories', () async {
      await fileSystem.writeText('one.txt', '1');
      await fileSystem.move('one.txt', 'moved/one.txt', createParents: true);
      expect(await fileSystem.exists('one.txt'), isFalse);
      expect(await fileSystem.readText('moved/one.txt'), '1');

      await fileSystem.createDirectory('folder');
      await fileSystem.writeText('folder/child.txt', '2');
      await fileSystem.move('folder', 'renamed');
      expect(await fileSystem.readText('renamed/child.txt'), '2');
    });

    test('refuses to overwrite without permission', () async {
      await fileSystem.writeText('a.txt', 'a');
      await fileSystem.writeText('b.txt', 'b');

      expect(
        () => fileSystem.move('a.txt', 'b.txt'),
        throwsA(isA<SandboxFileSystemException>()),
      );
      expect(
        () => fileSystem.copy('a.txt', 'b.txt'),
        throwsA(isA<SandboxFileSystemException>()),
      );
    });

    test('overwrites files when allowed', () async {
      await fileSystem.writeText('a.txt', 'new');
      await fileSystem.writeText('b.txt', 'old');
      await fileSystem.move('a.txt', 'b.txt', overwrite: true);
      expect(await fileSystem.readText('b.txt'), 'new');

      await fileSystem.writeText('c.txt', 'copy');
      await fileSystem.copy('c.txt', 'b.txt', overwrite: true);
      expect(await fileSystem.readText('b.txt'), 'copy');
    });

    test('copies files and rejects directory copies', () async {
      await fileSystem.writeText('source.txt', 'content');
      await fileSystem.copy('source.txt', 'copy.txt');
      expect(await fileSystem.readText('copy.txt'), 'content');

      await fileSystem.createDirectory('directory');
      expect(
        () => fileSystem.copy('directory', 'other'),
        throwsA(isA<SandboxFileSystemException>()),
      );
    });

    test('deletes files and directories', () async {
      await fileSystem.writeText('file.txt', 'x');
      await fileSystem.delete('file.txt');
      expect(await fileSystem.exists('file.txt'), isFalse);

      await fileSystem.createDirectory('dir');
      await fileSystem.writeText('dir/child.txt', 'x');
      expect(
        () => fileSystem.delete('dir'),
        throwsA(isA<FileSystemException>()),
      );
      await fileSystem.delete('dir', recursive: true);
      expect(await fileSystem.exists('dir'), isFalse);
    });

    test('rejects deleting or moving the workspace root', () async {
      expect(
        () => fileSystem.delete(WorkspacePath.root),
        throwsA(isA<SandboxFileSystemException>()),
      );
      expect(
        () => fileSystem.move(WorkspacePath.root, 'other'),
        throwsA(isA<SandboxFileSystemException>()),
      );
    });
  });

  group('limits and type errors', () {
    test('enforces maxBytes', () async {
      await fileSystem.writeText('a.txt', 'hello');
      expect(
        () => fileSystem.readBytes('a.txt', maxBytes: 2),
        throwsA(isA<SandboxFileSystemException>()),
      );
      expect(
        await fileSystem.readBytes('a.txt', maxBytes: 5),
        utf8.encode('hello'),
      );
    });

    test('rejects invalid UTF-8', () async {
      await fileSystem.writeBytes('binary.bin', [0xff, 0xfe]);
      expect(
        () => fileSystem.readText('binary.bin'),
        throwsA(isA<SandboxFileSystemException>()),
      );
    });

    test('reports missing paths and invalid entry types', () async {
      expect(
        () => fileSystem.readText('missing.txt'),
        throwsA(isA<SandboxFileSystemException>()),
      );
      expect(
        () => fileSystem.stat('missing.txt'),
        throwsA(isA<SandboxFileSystemException>()),
      );

      await fileSystem.createDirectory('dir');
      expect(
        () => fileSystem.readText('dir'),
        throwsA(isA<SandboxFileSystemException>()),
      );
      await fileSystem.writeText('file.txt', 'x');
      expect(
        () => fileSystem.list('file.txt'),
        throwsA(isA<SandboxFileSystemException>()),
      );
    });

    test('requires createParents when the parent is missing', () async {
      expect(
        () => fileSystem.writeText('missing/file.txt', 'x'),
        throwsA(isA<SandboxFileSystemException>()),
      );
      await fileSystem.writeText(
        'missing/file.txt',
        'x',
        createParents: true,
      );
      expect(await fileSystem.readText('missing/file.txt'), 'x');
    });
  });

  group('workspace boundaries', () {
    test('rejects traversal and absolute paths', () async {
      await File(p.join(outside.path, 'secret.txt')).writeAsString('secret');

      expect(
        () => fileSystem.readText('../secret.txt'),
        throwsA(isA<UnsafeWorkspacePathException>()),
      );
      expect(
        () => fileSystem.readText('/etc/passwd'),
        throwsA(isA<UnsafeWorkspacePathException>()),
      );
    });

    test('rejects symlink escapes for reads and writes', () async {
      await File(p.join(outside.path, 'secret.txt')).writeAsString('secret');
      await Link(p.join(root.path, 'escape')).create(outside.path);

      expect(
        () => fileSystem.readText('escape/secret.txt'),
        throwsA(isA<UnsafeWorkspacePathException>()),
      );
      expect(
        () => fileSystem.writeText(
          'escape/new.txt',
          'x',
          createParents: true,
        ),
        throwsA(isA<UnsafeWorkspacePathException>()),
      );

      final entries = await fileSystem.list(WorkspacePath.root);
      expect(entries.map((entry) => entry.relativePath), isNot(contains('escape')));
    });

    test('allows symlinks that stay inside the workspace', () async {
      await fileSystem.createDirectory('real');
      await fileSystem.writeText('real/file.txt', 'inside');
      await Link(p.join(root.path, 'alias')).create(p.join(root.path, 'real'));

      expect(await fileSystem.readText('alias/file.txt'), 'inside');
    });
  });
}
