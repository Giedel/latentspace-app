import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/workspace_repository.dart';
import 'package:path/path.dart' as p;

import '../../helpers/schema_v7_downgrade.dart';
import '../../helpers/schema_v10_downgrade.dart';
import '../../helpers/schema_v6_downgrade.dart';
import '../../helpers/test_database.dart';

void main() {
  group('notes schema', () {
    late AppDatabase database;

    setUp(() {
      database = createTestDatabase();
    });

    tearDown(() async {
      await database.close();
    });

    test('creates the notes table at schema version 5', () async {
      final version = await database
          .customSelect('PRAGMA user_version')
          .getSingle();
      expect(version.data['user_version'], 10);

      final columns = await database
          .customSelect('PRAGMA table_info(notes)')
          .get();
      final byName = {
        for (final row in columns) row.data['name'] as String: row.data,
      };

      expect(
        byName.keys,
        containsAll([
          'id',
          'title',
          'content',
          'created_at',
          'updated_at',
          'deleted_at',
        ]),
      );
      expect(byName['id']!['pk'], 1);
      expect(byName['title']!['notnull'], 1);
      expect(byName['content']!['notnull'], 1);
      expect(byName['created_at']!['notnull'], 1);
      expect(byName['updated_at']!['notnull'], 1);
      expect(byName['deleted_at']!['notnull'], 0);
    });

    test('round-trips a note and preserves its timestamps', () async {
      final created = DateTime(2026, 1, 2, 3, 4, 5);
      final updated = DateTime(2026, 1, 3, 4, 5, 6);
      await database
          .into(database.notes)
          .insert(
            NotesCompanion.insert(
              id: 'note-1',
              title: 'Shopping list',
              content: 'Milk\neggs',
              createdAt: created,
              updatedAt: updated,
            ),
          );

      final note = await (database.select(
        database.notes,
      )..where((t) => t.id.equals('note-1'))).getSingle();

      expect(note.title, 'Shopping list');
      expect(note.content, 'Milk\neggs');
      expect(note.createdAt, created);
      expect(note.updatedAt, updated);
      expect(note.deletedAt, isNull);
    });

    test('keeps deleted_at nullable for soft deletion', () async {
      await database
          .into(database.notes)
          .insert(
            NotesCompanion.insert(
              id: 'note-1',
              title: 'Temporary',
              content: 'Body',
              createdAt: DateTime(2026, 1, 2),
              updatedAt: DateTime(2026, 1, 2),
            ),
          );
      final deletedAt = DateTime(2026, 1, 4);
      await (database.update(database.notes)
            ..where((t) => t.id.equals('note-1')))
          .write(NotesCompanion(deletedAt: Value(deletedAt)));

      final note = await (database.select(
        database.notes,
      )..where((t) => t.id.equals('note-1'))).getSingle();
      expect(note.deletedAt, deletedAt);
    });

    test('creates the notes indexes', () async {
      final indexes = await database
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'index' "
            "AND tbl_name = 'notes'",
          )
          .get();

      expect(
        indexes.map((row) => row.data['name']),
        containsAll(['idx_notes_updated_at', 'idx_notes_deleted_at']),
      );
    });
  });

  group('version 4 to version 5 migration', () {
    late Directory directory;
    late File databaseFile;
    var databases = <AppDatabase>[];

    AppDatabase openDatabase() {
      final database = AppDatabase(NativeDatabase(databaseFile));
      databases.add(database);
      return database;
    }

    Future<void> closeDatabase(AppDatabase database) async {
      await database.close();
      databases.remove(database);
    }

    setUp(() async {
      directory = await Directory.systemTemp.createTemp(
        'latentspace_notes_migration_',
      );
      databaseFile = File(p.join(directory.path, 'latentspace.sqlite'));
      databases = [];
    });

    tearDown(() async {
      for (final database in databases) {
        await database.close();
      }
      databases = [];
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    });

    test('upgrades to version 5, creates notes, and preserves data', () async {
      final versionFive = openDatabase();
      final workspace = await WorkspaceRepository(versionFive.workspaceDao)
          .add(name: 'Workspace', rootUri: 'content://tree/workspace');
      final task = await AgentTaskRepository(versionFive.agentTaskDao)
          .create(userRequest: 'Preserve me', workspaceId: workspace.id);

      // Rebuild the version 4 shape: the notes table and v6 additions did not
      // exist yet.
      await versionFive.customStatement('PRAGMA foreign_keys = OFF');
      await downgradeSchemaV10(versionFive);
      await downgradeSchemaV7(versionFive);
      await downgradeSchemaV6(versionFive);
      await versionFive.customStatement('PRAGMA foreign_keys = ON');
      await versionFive.customStatement('DROP TABLE IF EXISTS notes');
      await versionFive.customStatement('PRAGMA user_version = 4');
      await closeDatabase(versionFive);

      final upgraded = openDatabase();

      final version = await upgraded
          .customSelect('PRAGMA user_version')
          .getSingle();
      expect(version.data['user_version'], 10);

      final columns = await upgraded
          .customSelect('PRAGMA table_info(notes)')
          .get();
      expect(columns.map((row) => row.data['name']), contains('id'));

      final indexes = await upgraded
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'index' "
            "AND tbl_name = 'notes'",
          )
          .get();
      expect(
        indexes.map((row) => row.data['name']),
        containsAll(['idx_notes_updated_at', 'idx_notes_deleted_at']),
      );

      expect(await upgraded.workspaceDao.findById(workspace.id), isNotNull);
      expect(await upgraded.agentTaskDao.findById(task.id), isNotNull);
    });
  });
}
