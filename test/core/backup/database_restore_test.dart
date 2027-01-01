import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/backup/backup_library.dart';
import 'package:latentspace/core/backup/backup_check.dart';
import 'package:latentspace/core/backup/database_restore.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';
import 'package:latentspace/core/notes/notes_service.dart';
import 'package:latentspace/core/trash/trash_service.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../../helpers/schema_v10_downgrade.dart';

void main() {
  late Directory root;
  late Directory support;
  late BackupLibrary library;
  late DatabaseRestore restore;

  File databaseIn(Directory folder) =>
      File(p.join(folder.path, AppDatabase.fileName));
  File ready() => File(p.join(support.path, 'restore', 'ready.sqlite'));
  File candidate() => File(p.join(support.path, 'restore', 'candidate.sqlite'));
  DatabaseRestore restoreIn(Directory folder) =>
      DatabaseRestore(support: () async => folder);

  Future<T> withDatabase<T>(
    File file,
    Future<T> Function(AppDatabase database) action,
  ) async {
    final database = AppDatabase(NativeDatabase(file));
    try {
      return await action(database);
    } finally {
      await database.close();
    }
  }

  Future<void> addNote(String title) => withDatabase(
    databaseIn(support),
    (database) =>
        NotesService(database.notesDao).createNote(title: title, content: ''),
  );

  Future<List<String>> notesIn(File file) => withDatabase(
    file,
    (database) async => [
      for (final note in await NotesService(
        database.notesDao,
      ).listActiveNotes())
        note.title,
    ]..sort(),
  );

  Future<List<String>> notes() => notesIn(databaseIn(support));

  /// A backup that holds "Old", while the app now holds "New" too.
  Future<BackupFile> backupThenChange() async {
    await addNote('Old');
    final backup = await withDatabase(databaseIn(support), library.create);
    await addNote('New');
    return backup;
  }

  void copyFolder(Directory from, Directory to) {
    to.createSync(recursive: true);
    for (final entry in from.listSync(recursive: true)) {
      final target = p.join(to.path, p.relative(entry.path, from: from.path));
      if (entry is Directory) Directory(target).createSync(recursive: true);
      if (entry is File) {
        Directory(p.dirname(target)).createSync(recursive: true);
        entry.copySync(target);
      }
    }
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('latentspace_restore_');
    support = Directory(p.join(root.path, 'support'))..createSync();
    library = BackupLibrary(
      folder: () async => Directory(p.join(support.path, 'backups')),
    );
    restore = restoreIn(support);
  });

  tearDown(() => root.delete(recursive: true));

  test('restores at the next start and keeps the replaced data', () async {
    final backup = await backupThenChange();

    await restore.prepare(backup);
    expect(await notes(), ['New', 'Old'], reason: 'nothing changes yet');
    expect(candidate().existsSync(), isFalse);

    await DatabaseRestore.applyPending(support);

    expect(await notes(), ['Old']);
    expect(ready().existsSync(), isFalse);
    final backups = await library.list();
    expect(backups, hasLength(2));
    expect(await notesIn(backups.first.file), ['New', 'Old']);
    final result = (await restore.readResult())!;
    expect(result.succeeded, isTrue);
    expect(result.safetyBackupAt, backups.first.createdAt);

    await restore.clearResult();
    expect(await restore.readResult(), isNull);
    await addNote('Later');
    await DatabaseRestore.applyPending(support);
    expect(await notes(), ['Later', 'Old'], reason: 'it is applied once');
  });

  test('a start without a restore changes nothing', () async {
    await addNote('Mine');

    await DatabaseRestore.applyPending(support);

    expect(await notes(), ['Mine']);
    expect(await restore.readResult(), isNull);
    expect(await library.list(), isEmpty);
  });

  test('a cancelled restore is not applied', () async {
    await restore.prepare(await backupThenChange());

    await restore.cancel();
    await DatabaseRestore.applyPending(support);

    expect(await notes(), ['New', 'Old']);
    expect(await restore.readResult(), isNull);
  });

  test('restarts the trash period and asks for permissions again', () async {
    final backup = await withDatabase(databaseIn(support), (database) async {
      final settings = SettingsRepository(database.settingsDao);
      await settings.setString(
        TrashService.retentionStartKey,
        DateTime.utc(2020).toIso8601String(),
      );
      await settings.setPermissionPromptMode(PermissionPromptMode.neverAsk);
      await settings.setString('theme', 'dark');
      return library.create(database);
    });
    final before = DateTime.now().toUtc();

    await restore.prepare(backup);
    await DatabaseRestore.applyPending(support);

    await withDatabase(databaseIn(support), (database) async {
      final settings = SettingsRepository(database.settingsDao);
      final start = await settings.getString(TrashService.retentionStartKey);
      expect(DateTime.parse(start!).isBefore(before), isFalse);
      expect(
        await settings.getPermissionPromptMode(),
        PermissionPromptMode.defaultMode,
      );
      expect(await settings.getString('theme'), 'dark');
    });
  });

  group('refuses', () {
    late BackupFile backup;

    setUp(() async => backup = await backupThenChange());

    Future<void> expectRefused(RestoreProblem problem) async {
      await expectLater(
        restore.prepare(backup),
        throwsA(
          isA<RestoreException>().having((e) => e.problem, 'problem', problem),
        ),
      );
      expect(ready().existsSync(), isFalse);
      expect(candidate().existsSync(), isFalse);
      await DatabaseRestore.applyPending(support);
      expect(await notes(), ['New', 'Old']);
    }

    void change(void Function(Database handle) action) {
      final handle = sqlite3.open(backup.file.path);
      action(handle);
      handle.close();
    }

    test('a damaged file', () async {
      final bytes = backup.file.readAsBytesSync();
      bytes.fillRange(4096, bytes.length ~/ 2, 0x5a);
      backup.file.writeAsBytesSync(bytes);
      await expectRefused(RestoreProblem.unusable);
    });

    test('a file that is not a database', () async {
      backup.file.writeAsStringSync('hello');
      await expectRefused(RestoreProblem.unusable);
    });

    test('a missing file', () async {
      backup.file.deleteSync();
      await expectRefused(RestoreProblem.unusable);
    });

    test('the database of another app', () async {
      backup.file.deleteSync();
      change((handle) {
        handle
          ..execute('CREATE TABLE songs (id INTEGER)')
          ..userVersion = 3;
      });
      await expectRefused(RestoreProblem.unusable);
    });

    test('a newer schema', () async {
      change(
        (handle) => handle.userVersion = AppDatabase.currentSchemaVersion + 1,
      );
      await expectRefused(RestoreProblem.newerVersion);
    });

    test('a backup whose upgrade fails', () async {
      change((handle) {
        handle
          ..execute('DROP TABLE file_snapshots')
          ..userVersion = 5;
      });
      await expectRefused(RestoreProblem.failed);
    });
  });

  test('a refused backup leaves no older restore pending', () async {
    final backup = await backupThenChange();
    await restore.prepare(backup);
    backup.file.writeAsStringSync('hello');

    await expectLater(
      restore.prepare(backup),
      throwsA(isA<RestoreException>()),
    );

    expect(ready().existsSync(), isFalse);
  });

  test('upgrades a backup from before tasks had a goal outcome', () async {
    final backup = await backupThenChange();
    final old = sqlite3.open(backup.file.path);
    schemaV11Removals.forEach(old.execute);
    old
      ..execute(
        'INSERT INTO agent_tasks (id, user_request, status, created_at) '
        "VALUES ('task-1', 'Plan my week', 'completed', 1767225600)",
      )
      ..userVersion = 10
      ..close();

    await restore.prepare(backup);
    await DatabaseRestore.applyPending(support);

    final database = AppDatabase(NativeDatabase(databaseIn(support)));
    final task = (await database.agentTaskDao.findById('task-1'))!;
    expect(task.status, 'completed');
    expect(task.goalOutcome, isNull);
    await database.close();
  });

  test('upgrades a backup with an older schema', () async {
    final backup = await backupThenChange();
    final old = sqlite3.open(backup.file.path);
    [...schemaV11Removals, ...schemaV10Removals].forEach(old.execute);
    for (final table in ['events', 'links', 'tags', 'items']) {
      old.execute('DROP TABLE memory_$table');
    }
    old
      ..userVersion = 8
      ..close();

    await restore.prepare(backup);
    await DatabaseRestore.applyPending(support);

    final handle = sqlite3.open(databaseIn(support).path);
    expect(handle.userVersion, AppDatabase.currentSchemaVersion);
    handle.close();
    expect(await notes(), ['Old']);
  });

  test('keeps the data when the safety backup cannot be made', () async {
    final backup = await backupThenChange();
    await restore.prepare(backup);
    // Stands in for a full disk: no file can be created in this folder.
    Directory(p.join(support.path, 'backups')).deleteSync(recursive: true);
    File(p.join(support.path, 'backups')).writeAsStringSync('');

    await DatabaseRestore.applyPending(support);

    expect(await notes(), ['New', 'Old']);
    expect((await restore.readResult())!.succeeded, isFalse);
    expect(ready().existsSync(), isFalse);
  });

  test('keeps the data when the prepared file was damaged since', () async {
    await restore.prepare(await backupThenChange());
    ready().writeAsStringSync('hello');

    await DatabaseRestore.applyPending(support);

    expect(await notes(), ['New', 'Old']);
    expect((await restore.readResult())!.succeeded, isFalse);
  });

  test(
    'an old write-ahead log is saved and never meets the new file',
    () async {
      final backup = await backupThenChange();
      await restore.prepare(backup);
      // Copy the files of an open database, as a killed app leaves them.
      final live = Directory(p.join(root.path, 'live'));
      copyFolder(support, live);
      final handle = sqlite3.open(databaseIn(live).path)
        ..execute('PRAGMA journal_mode = WAL')
        ..execute('PRAGMA wal_autocheckpoint = 0')
        ..execute(
          "UPDATE notes SET title = 'Only in the log' WHERE title = 'New'",
        );
      final killed = Directory(p.join(root.path, 'killed'));
      copyFolder(live, killed);
      handle.close();
      final log = File('${databaseIn(killed).path}-wal');
      expect(log.lengthSync(), greaterThan(0));

      await DatabaseRestore.applyPending(killed);

      expect(await notesIn(databaseIn(killed)), ['Old']);
      expect(log.existsSync(), isFalse);
      final safety = (await restoreIn(killed).readResult())!.safetyBackupAt!;
      expect(
        await notesIn(
          File(p.join(killed.path, 'backups', BackupLibrary.nameFor(safety))),
        ),
        ['Old', 'Only in the log'],
      );
    },
  );

  test('a stop after any step is finished by the next start', () async {
    await restore.prepare(await backupThenChange());
    final stops = <RestoreStep, Directory>{};
    final pending = Directory(p.join(root.path, 'pending'));
    copyFolder(support, pending);

    await applyRestore(
      support.path,
      onStep: (step) => copyFolder(
        support,
        stops[step] = Directory(p.join(root.path, step.name)),
      ),
    );

    expect(stops.keys, RestoreStep.values);
    for (final MapEntry(key: step, value: folder) in stops.entries) {
      if (step.index < RestoreStep.replaced.index) {
        // Until the swap, opening the current data shows all of it.
        final check = Directory(p.join(root.path, 'check-${step.name}'));
        copyFolder(folder, check);
        expect(await notesIn(databaseIn(check)), [
          'New',
          'Old',
        ], reason: step.name);
      }
      await DatabaseRestore.applyPending(folder);

      expect(await notesIn(databaseIn(folder)), ['Old'], reason: step.name);
      final result = (await restoreIn(folder).readResult())!;
      expect(result.succeeded, isTrue, reason: step.name);
      expect(result.safetyBackupAt, isNotNull, reason: step.name);
      final backups = Directory(p.join(folder.path, 'backups')).listSync();
      expect(backups, hasLength(2), reason: 'one safety backup: ${step.name}');
    }
  });

  test('a leftover candidate is deleted at the next start', () async {
    await addNote('Mine');
    candidate()
      ..parent.createSync()
      ..writeAsStringSync('half a copy');

    await DatabaseRestore.applyPending(support);

    expect(candidate().existsSync(), isFalse);
    expect(await notes(), ['Mine']);
    expect(await restore.readResult(), isNull);
  });
}
