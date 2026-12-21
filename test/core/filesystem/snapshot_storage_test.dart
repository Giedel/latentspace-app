import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/filesystem/snapshot_storage.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory directory;
  late Directory outside;
  late DirectorySnapshotStorage storage;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('latentspace_storage_');
    outside = await Directory.systemTemp.createTemp('latentspace_storage_out_');
    storage = await DirectorySnapshotStorage.open(directory);
  });

  tearDown(() async {
    for (final dir in [directory, outside]) {
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    }
  });

  group('root validation', () {
    test('rejects a file at the root before creating anything', () async {
      final file = File(p.join(directory.path, 'root-file'))
        ..writeAsStringSync('x');

      await expectLater(
        DirectorySnapshotStorage.open(Directory(file.path)),
        throwsA(isA<SnapshotStorageException>()),
      );
      expect(await file.readAsString(), 'x');
    });

    test('rejects a broken symlink root with a clear error', () async {
      final link = Link(p.join(directory.path, 'broken-root'));
      try {
        await link.create(p.join(directory.path, 'missing-target'));
      } on FileSystemException {
        return;
      }

      await expectLater(
        DirectorySnapshotStorage.open(Directory(link.path)),
        throwsA(isA<SnapshotStorageException>()),
      );
    });

    test('rejects a root that is a symbolic link', () async {
      final linked = Directory(p.join(directory.path, 'linked'))
        ..parent.createSync(recursive: true);
      try {
        Link(linked.path).createSync(outside.path);
      } on FileSystemException {
        return;
      }

      await expectLater(
        DirectorySnapshotStorage.open(linked),
        throwsA(isA<SnapshotStorageException>()),
      );
    });

    test('rejects a root that does not match the expected path', () async {
      await expectLater(
        DirectorySnapshotStorage.open(
          directory,
          expectedCanonicalRoot: outside.path,
        ),
        throwsA(isA<SnapshotStorageException>()),
      );
    });

    test('accepts a root that matches the expected path', () async {
      final canonical = await directory.resolveSymbolicLinks();

      final reopened = await DirectorySnapshotStorage.open(
        directory,
        expectedCanonicalRoot: canonical,
      );
      final locator = await reopened.save('snapshot-2', [1, 2]);

      expect(reopened.canonicalRoot, canonical);
      expect(await reopened.exists(locator), isTrue);
    });
  });

  group('round trips', () {
    test('saves, loads, and deletes bytes', () async {
      final locator = await storage.save('snapshot-1', [1, 2, 3]);
      expect(p.isWithin(directory.path, locator), isTrue);
      expect(await storage.load(locator), [1, 2, 3]);

      await storage.delete(locator);
      expect(
        () => storage.load(locator),
        throwsA(isA<SnapshotStorageException>()),
      );
    });

    test('deleting a missing snapshot is a no-op', () async {
      await storage.delete(p.join(directory.path, 'does-not-exist'));
    });

    test('reports whether a stored snapshot exists', () async {
      final locator = await storage.save('snapshot-1', [1, 2, 3]);
      expect(await storage.exists(locator), isTrue);

      await storage.delete(locator);
      expect(await storage.exists(locator), isFalse);
      expect(
        await storage.exists(p.join(directory.path, 'does-not-exist')),
        isFalse,
      );
    });

    test('rejects invalid snapshot ids', () async {
      for (final id in ['', '.', '..', 'a/b', r'a\b']) {
        await expectLater(
          storage.save(id, [1]),
          throwsA(isA<SnapshotStorageException>()),
          reason: 'Expected rejection for id "$id"',
        );
      }
    });
  });

  group('locator validation', () {
    test('rejects relative and outside locators', () async {
      await File(p.join(outside.path, 'outside')).writeAsString('secret');

      await expectLater(
        storage.load('relative/path'),
        throwsA(isA<SnapshotStorageException>()),
      );
      await expectLater(
        storage.load(p.join(outside.path, 'outside')),
        throwsA(isA<SnapshotStorageException>()),
      );
      await expectLater(
        storage.delete(p.join(outside.path, 'outside')),
        throwsA(isA<SnapshotStorageException>()),
      );
      await expectLater(
        storage.exists(p.join(outside.path, 'outside')),
        throwsA(isA<SnapshotStorageException>()),
      );
      expect(
        await File(p.join(outside.path, 'outside')).readAsString(),
        'secret',
      );
    });

    test(
      'rejects a planted link that escapes the snapshot directory',
      () async {
        final outsideFile = File(p.join(outside.path, 'victim'));
        await outsideFile.writeAsString('victim');
        final planted = p.join(directory.path, 'planted');
        await Link(planted).create(outsideFile.path);

        await expectLater(
          storage.load(planted),
          throwsA(isA<SnapshotStorageException>()),
        );
        await expectLater(
          storage.delete(planted),
          throwsA(isA<SnapshotStorageException>()),
        );

        expect(await outsideFile.readAsString(), 'victim');
        expect(await Link(planted).exists(), isTrue);
      },
    );

    test('rejects a broken link in the locator chain', () async {
      final broken = p.join(directory.path, 'broken');
      await Link(broken).create(p.join(directory.path, 'missing'));

      await expectLater(
        storage.load(broken),
        throwsA(
          isA<SnapshotStorageException>().having(
            (error) => error.message,
            'message',
            contains('Broken symbolic link'),
          ),
        ),
      );
    });

    test('refuses to save through a planted symbolic link', () async {
      final outsideFile = File(p.join(outside.path, 'victim'));
      await outsideFile.writeAsString('victim');
      final planted = p.join(directory.path, 'planted');
      await Link(planted).create(outsideFile.path);

      await expectLater(
        storage.save('planted', [9, 9, 9]),
        throwsA(
          isA<SnapshotStorageException>().having(
            (error) => error.message,
            'message',
            contains('symbolic link'),
          ),
        ),
      );
      expect(await outsideFile.readAsString(), 'victim');
    });
  });
}
