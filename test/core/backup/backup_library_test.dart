import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/backup/backup_library.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_backup_service.dart';
import 'package:path/path.dart' as p;

import '../../helpers/test_database.dart';

Matcher _failsWith(DatabaseBackupErrorCode code) =>
    throwsA(isA<DatabaseBackupException>().having((e) => e.code, 'code', code));

void main() {
  late Directory root;
  late Directory folder;
  late AppDatabase database;
  late DateTime now;
  late BackupLibrary library;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('latentspace_library_');
    folder = Directory(p.join(root.path, 'backups'));
    database = createTestDatabase();
    now = DateTime.utc(2026, 12, 29, 6, 30, 5, 42);
    library = BackupLibrary(folder: () async => folder, now: () => now);
  });

  tearDown(() async {
    await database.close();
    await root.delete(recursive: true);
  });

  test('creates a verified backup with a dated name', () async {
    final backup = await library.create(database);

    expect(backup.name, 'latentspace-20261229-063005042Z.sqlite');
    expect(backup.createdAt, now);
    expect(backup.sizeInBytes, await backup.file.length());
    await library.verify(backup);
  });

  test('lists nothing before the folder exists', () async {
    expect(await library.list(), isEmpty);
    expect(await folder.exists(), isFalse);
  });

  test('lists backups newest first and ignores unrelated files', () async {
    final first = await library.create(database);
    now = now.add(const Duration(days: 1));
    final second = await library.create(database);
    for (final name in [
      'notes.txt',
      'latentspace.sqlite',
      'latentspace-20260231-000000000Z.sqlite',
      '.${first.name}.1.tmp',
    ]) {
      await File(p.join(folder.path, name)).writeAsString('x');
    }
    await Directory(
      p.join(folder.path, 'latentspace-20260101-000000000Z.sqlite'),
    ).create();

    final listed = await library.list();

    expect(listed.map((b) => b.name), [second.name, first.name]);
    expect(listed.first.createdAt, now);
  });

  test(
    'deletes only the chosen backup, and accepts one already gone',
    () async {
      final first = await library.create(database);
      now = now.add(const Duration(minutes: 1));
      final second = await library.create(database);

      await library.delete(first);
      await library.delete(first);

      expect((await library.list()).map((b) => b.name), [second.name]);
    },
  );

  test('refuses to delete a file outside the library', () async {
    final backup = await library.create(database);
    final copy = await backup.file.copy(p.join(root.path, backup.name));

    await expectLater(
      library.delete(BackupFile(file: copy, createdAt: now, sizeInBytes: 1)),
      throwsArgumentError,
    );
    expect(await copy.exists(), isTrue);
  });

  test('a damaged file is still listed but fails verification', () async {
    final backup = await library.create(database);
    await backup.file.writeAsString('not a database');

    final listed = await library.list();

    expect(listed, hasLength(1));
    await expectLater(
      library.verify(listed.single),
      _failsWith(DatabaseBackupErrorCode.backupCorrupted),
    );
  });

  test('reports a folder that cannot be created as a failed backup', () async {
    await File(folder.path).writeAsString('in the way');

    await expectLater(
      library.create(database),
      _failsWith(DatabaseBackupErrorCode.backupFailed),
    );
  });
}
