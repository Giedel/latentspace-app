import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_backup_service.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';
import 'package:latentspace/core/memory/memory_models.dart';
import 'package:latentspace/core/memory/memory_service.dart';
import 'package:latentspace/core/notes/notes_service.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

void main() {
  const backupService = DatabaseBackupService();
  late Directory tempDir;
  late File dbFile;
  late File backupFile;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('latentspace_backup_test_');
    dbFile = File(p.join(tempDir.path, 'latentspace.sqlite'));
    backupFile = File(p.join(tempDir.path, 'backup.sqlite'));
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'round-trip backup and restore preserves notes, todos, and memory',
    () async {
      final db = AppDatabase(NativeDatabase(dbFile));
      final notes = NotesService(db.notesDao);
      final memory = MemoryService(
        items: db.memoryItemDao,
        tags: db.memoryTagDao,
        links: db.memoryLinkDao,
        events: db.memoryEventDao,
        settings: SettingsRepository(db.settingsDao),
      );

      final note = await notes.createNote(
        title: 'Backup Note',
        content: 'Keep this safe',
      );
      await db.todoItemDao.insertTodo(
        TodoItemsCompanion.insert(
          id: 'todo-1',
          title: 'Verify backup',
          createdAt: DateTime.utc(2026, 12, 25),
          updatedAt: DateTime.utc(2026, 12, 25),
        ),
      );
      await memory.contribute(
        const MemoryContribution(
          value: 'User prefers local backups',
          kind: MemoryKind.preference,
          source: MemorySource(type: MemorySourceType.user, label: 'User'),
        ),
      );

      await backupService.createBackup(db, backupFile);
      await backupService.verifyBackup(backupFile);

      // Refuses overwriting existing backup without overwrite: true.
      await expectLater(
        () => backupService.createBackup(db, backupFile),
        throwsA(
          isA<DatabaseBackupException>().having(
            (e) => e.code,
            'code',
            DatabaseBackupErrorCode.destinationExists,
          ),
        ),
      );

      // Mutate live DB after backup.
      await notes.createNote(title: 'After Backup', content: 'Should vanish');
      await db.close();

      // Refuses restore when databaseClosed is false.
      await expectLater(
        () => backupService.restoreBackup(
          backupFile: backupFile,
          targetFile: dbFile,
          databaseClosed: false,
        ),
        throwsA(
          isA<DatabaseBackupException>().having(
            (e) => e.code,
            'code',
            DatabaseBackupErrorCode.databaseStillOpen,
          ),
        ),
      );

      // Plant stale WAL/SHM sidecar files to ensure safe removal on restore.
      final walFile = File('${dbFile.path}-wal');
      final shmFile = File('${dbFile.path}-shm');
      await walFile.writeAsString('stale wal');
      await shmFile.writeAsString('stale shm');

      await backupService.restoreBackup(
        backupFile: backupFile,
        targetFile: dbFile,
        databaseClosed: true,
      );
      expect(await walFile.exists(), isFalse);
      expect(await shmFile.exists(), isFalse);

      final reopened = AppDatabase(NativeDatabase(dbFile));
      addTearDown(reopened.close);
      final restoredNotes = await NotesService(reopened.notesDao)
          .listActiveNotes();
      expect(restoredNotes.map((n) => n.id), [note.id]);
      final restoredTodos = await reopened.todoItemDao.getActiveTodos();
      expect(restoredTodos.map((t) => t.id), ['todo-1']);
      final restoredMemory = await MemoryService(
        items: reopened.memoryItemDao,
        tags: reopened.memoryTagDao,
        links: reopened.memoryLinkDao,
        events: reopened.memoryEventDao,
        settings: SettingsRepository(reopened.settingsDao),
      ).query(const MemoryQuery());
      expect(restoredMemory.map((m) => m.item.value), [
        'User prefers local backups',
      ]);
    },
  );

  test(
    'rejects missing, empty, and corrupted backups without harming live DB',
    () async {
      final db = AppDatabase(NativeDatabase(dbFile));
      final notes = NotesService(db.notesDao);
      await notes.createNote(title: 'Original', content: 'Must survive');
      await db.close();

      // Missing backup.
      await expectLater(
        () => backupService.restoreBackup(
          backupFile: File(p.join(tempDir.path, 'does-not-exist.sqlite')),
          targetFile: dbFile,
          databaseClosed: true,
        ),
        throwsA(
          isA<DatabaseBackupException>().having(
            (e) => e.code,
            'code',
            DatabaseBackupErrorCode.backupNotFound,
          ),
        ),
      );

      // Empty backup.
      final emptyFile = File(p.join(tempDir.path, 'empty.sqlite'));
      await emptyFile.writeAsBytes(const []);
      await expectLater(
        () => backupService.restoreBackup(
          backupFile: emptyFile,
          targetFile: dbFile,
          databaseClosed: true,
        ),
        throwsA(
          isA<DatabaseBackupException>().having(
            (e) => e.code,
            'code',
            DatabaseBackupErrorCode.backupCorrupted,
          ),
        ),
      );

      // Corrupted backup.
      final corruptFile = File(p.join(tempDir.path, 'corrupt.sqlite'));
      await corruptFile.writeAsString('not a sqlite database at all');
      await expectLater(
        () => backupService.restoreBackup(
          backupFile: corruptFile,
          targetFile: dbFile,
          databaseClosed: true,
        ),
        throwsA(
          isA<DatabaseBackupException>().having(
            (e) => e.code,
            'code',
            DatabaseBackupErrorCode.backupCorrupted,
          ),
        ),
      );

      // Original DB must still be completely intact.
      final checkHandle = sqlite3.open(dbFile.path, mode: OpenMode.readOnly);
      addTearDown(checkHandle.close);
      expect(
        checkHandle.select('PRAGMA integrity_check').first.values.first,
        'ok',
      );
      final reopened = AppDatabase(NativeDatabase(dbFile));
      addTearDown(reopened.close);
      expect(
        (await NotesService(
          reopened.notesDao,
        ).listActiveNotes()).map((n) => n.title),
        ['Original'],
      );
    },
  );

  test('rejects backups with foreign-key violations', () async {
    final fkFile = File(p.join(tempDir.path, 'fk-violation.sqlite'));
    final handle = sqlite3.open(fkFile.path);
    handle.execute('PRAGMA foreign_keys = OFF');
    handle.execute('CREATE TABLE parent (id TEXT PRIMARY KEY)');
    handle.execute(
      'CREATE TABLE child (id TEXT PRIMARY KEY, parent_id TEXT REFERENCES parent(id))',
    );
    handle.execute(
      "INSERT INTO child (id, parent_id) VALUES ('child-1', 'missing-parent')",
    );
    handle.close();

    await expectLater(
      () => backupService.verifyBackup(fkFile),
      throwsA(
        isA<DatabaseBackupException>().having(
          (e) => e.code,
          'code',
          DatabaseBackupErrorCode.backupCorrupted,
        ),
      ),
    );
  });
}
