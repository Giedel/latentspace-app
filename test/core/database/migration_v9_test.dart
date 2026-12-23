import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/workspace_repository.dart';
import 'package:path/path.dart' as p;

import '../../helpers/schema_v6_downgrade.dart';
import '../../helpers/schema_v7_downgrade.dart';
import '../../helpers/schema_v8_downgrade.dart';
import '../../helpers/test_database.dart';

/// Inserts one valid memory item with raw SQL and returns nothing.
Future<void> insertMemoryItem(
  AppDatabase database, {
  String id = 'memory-1',
  String kind = 'fact',
  String state = 'active',
  String sensitivity = 'normal',
  String? workspaceId,
  String? memoryKey,
  String? contentHash,
  String? deletedAt,
}) {
  return database.customStatement(
    'INSERT INTO memory_items '
    '(id, workspace_id, kind, memory_key, value, source_type, origin, '
    'sensitivity, confidence, content_hash, state, created_at, updated_at, '
    'deleted_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
    [
      id,
      workspaceId,
      kind,
      memoryKey,
      'User prefers dark mode',
      'user',
      'user',
      sensitivity,
      0.9,
      contentHash ?? 'hash-$id',
      state,
      1000,
      1000,
      deletedAt,
    ],
  );
}

void main() {
  group('memory schema', () {
    late AppDatabase database;

    setUp(() {
      database = createTestDatabase();
    });

    tearDown(() async {
      await database.close();
    });

    Future<Map<String, Map<String, Object?>>> columnsOf(String table) async {
      final rows = await database
          .customSelect('PRAGMA table_info($table)')
          .get();
      return {for (final row in rows) row.data['name'] as String: row.data};
    }

    test('reports schema version 9', () async {
      final version = await database
          .customSelect('PRAGMA user_version')
          .getSingle();
      expect(version.data['user_version'], 9);
    });

    test('creates the memory items table', () async {
      final columns = await columnsOf('memory_items');
      expect(
        columns.keys,
        containsAll([
          'id',
          'workspace_id',
          'kind',
          'memory_key',
          'value',
          'source_type',
          'source_id',
          'source_label',
          'origin',
          'sensitivity',
          'confidence',
          'revision',
          'content_hash',
          'state',
          'created_at',
          'updated_at',
          'last_accessed_at',
          'expires_at',
          'deleted_at',
        ]),
      );
      expect(columns['id']!['pk'], 1);
      expect(columns['workspace_id']!['notnull'], 0);
      expect(columns['kind']!['notnull'], 1);
      expect(columns['memory_key']!['notnull'], 0);
      expect(columns['value']!['notnull'], 1);
      expect(columns['source_type']!['notnull'], 1);
      expect(columns['source_id']!['notnull'], 0);
      expect(columns['source_label']!['notnull'], 0);
      expect(columns['origin']!['notnull'], 1);
      expect(columns['sensitivity']!['notnull'], 1);
      expect(columns['confidence']!['notnull'], 1);
      expect(columns['revision']!['notnull'], 1);
      expect(columns['revision']!['dflt_value'], '1');
      expect(columns['content_hash']!['notnull'], 1);
      expect(columns['state']!['notnull'], 1);
      expect(columns['created_at']!['notnull'], 1);
      expect(columns['updated_at']!['notnull'], 1);
      expect(columns['last_accessed_at']!['notnull'], 0);
      expect(columns['expires_at']!['notnull'], 0);
      expect(columns['deleted_at']!['notnull'], 0);

      final foreignKeys = await database
          .customSelect('PRAGMA foreign_key_list(memory_items)')
          .get();
      final byColumn = {
        for (final row in foreignKeys) row.data['from'] as String: row.data,
      };
      expect(byColumn['workspace_id']!['table'], 'workspaces');
      expect(byColumn['workspace_id']!['on_delete'], 'SET NULL');
    });

    test('creates the memory tags table', () async {
      final columns = await columnsOf('memory_tags');
      expect(columns.keys, containsAll(['memory_id', 'tag']));
      expect(columns['memory_id']!['pk'], 1);
      expect(columns['tag']!['pk'], 2);

      final foreignKeys = await database
          .customSelect('PRAGMA foreign_key_list(memory_tags)')
          .get();
      final byColumn = {
        for (final row in foreignKeys) row.data['from'] as String: row.data,
      };
      expect(byColumn['memory_id']!['table'], 'memory_items');
      expect(byColumn['memory_id']!['on_delete'], 'CASCADE');
    });

    test('creates the memory links table', () async {
      final columns = await columnsOf('memory_links');
      expect(
        columns.keys,
        containsAll([
          'id',
          'memory_id',
          'target_type',
          'target_id',
          'relationship',
        ]),
      );
      expect(columns['id']!['pk'], 1);

      final foreignKeys = await database
          .customSelect('PRAGMA foreign_key_list(memory_links)')
          .get();
      final byColumn = {
        for (final row in foreignKeys) row.data['from'] as String: row.data,
      };
      expect(byColumn['memory_id']!['table'], 'memory_items');
      expect(byColumn['memory_id']!['on_delete'], 'CASCADE');
    });

    test('creates the memory events table', () async {
      final columns = await columnsOf('memory_events');
      expect(
        columns.keys,
        containsAll([
          'id',
          'memory_id',
          'action',
          'actor',
          'prior_value',
          'new_value',
          'detail_json',
          'at',
        ]),
      );
      expect(columns['id']!['pk'], 1);
      expect(columns['prior_value']!['notnull'], 0);
      expect(columns['new_value']!['notnull'], 0);
      expect(columns['detail_json']!['notnull'], 0);

      final foreignKeys = await database
          .customSelect('PRAGMA foreign_key_list(memory_events)')
          .get();
      final byColumn = {
        for (final row in foreignKeys) row.data['from'] as String: row.data,
      };
      expect(byColumn['memory_id']!['table'], 'memory_items');
      expect(byColumn['memory_id']!['on_delete'], 'CASCADE');
    });

    test('creates the memory indexes, including the partial ones', () async {
      final indexes = await database
          .customSelect(
            "SELECT name, sql FROM sqlite_master WHERE type = 'index' "
            "AND tbl_name IN ('memory_items', 'memory_tags', 'memory_links')",
          )
          .get();
      final byName = {
        for (final row in indexes) row.data['name'] as String: row.data['sql'],
      };

      expect(
        byName.keys,
        containsAll([
          'idx_memory_items_state_sensitivity_updated_at',
          'idx_memory_items_kind_state',
          'idx_memory_items_source_type_source_id',
          'idx_memory_items_memory_key_active',
          'idx_memory_items_content_hash_active',
          'idx_memory_tags_tag_memory_id',
          'idx_memory_links_target_type_target_id',
        ]),
      );
      expect(
        byName['idx_memory_items_memory_key_active'],
        contains('WHERE deleted_at IS NULL'),
      );
      expect(
        byName['idx_memory_items_content_hash_active'],
        contains('WHERE deleted_at IS NULL'),
      );
    });

    test('partial indexes only serve non-deleted lookups', () async {
      Future<String> plan(String sql) async {
        final rows = await database
            .customSelect('EXPLAIN QUERY PLAN $sql')
            .get();
        return [for (final row in rows) row.data['detail']].join('\n');
      }

      expect(
        await plan(
          'SELECT * FROM memory_items '
          "WHERE memory_key = 'key' AND deleted_at IS NULL",
        ),
        contains('idx_memory_items_memory_key_active'),
      );
      expect(
        await plan("SELECT * FROM memory_items WHERE memory_key = 'key'"),
        isNot(contains('idx_memory_items_memory_key_active')),
      );
      expect(
        await plan(
          'SELECT * FROM memory_items '
          "WHERE content_hash = 'hash' AND deleted_at IS NULL",
        ),
        contains('idx_memory_items_content_hash_active'),
      );
    });

    test('rejects invalid enum values', () async {
      await expectLater(
        database.customStatement(
          'INSERT INTO memory_items (id, kind) VALUES (?, ?)',
          ['bad', 'unknown_kind'],
        ),
        throwsA(isA<SqliteException>()),
      );
      await insertMemoryItem(database);
      await expectLater(
        database.customStatement(
          'INSERT INTO memory_links '
          '(id, memory_id, target_type, target_id, relationship) '
          'VALUES (?, ?, ?, ?, ?)',
          ['link-1', 'memory-1', 'note', 'note-1', 'related_to'],
        ),
        throwsA(isA<SqliteException>()),
      );
      await expectLater(
        database.customStatement(
          'INSERT INTO memory_events '
          '(id, memory_id, action, actor, at) VALUES (?, ?, ?, ?, ?)',
          ['event-1', 'memory-1', 'merged', 'user', 1000],
        ),
        throwsA(isA<SqliteException>()),
      );
    });

    test('rejects out-of-range confidence and revision', () async {
      await insertMemoryItem(database, id: 'valid');
      await expectLater(
        database.customStatement(
          'INSERT INTO memory_items '
          '(id, kind, value, source_type, origin, sensitivity, confidence, '
          'content_hash, state, created_at, updated_at) '
          'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
          [
            'memory-1',
            'fact',
            'v',
            'user',
            'user',
            'normal',
            1.5,
            'h',
            'active',
            1,
            1,
          ],
        ),
        throwsA(isA<SqliteException>()),
      );
      await expectLater(
        database.customStatement(
          'INSERT INTO memory_items '
          '(id, kind, value, source_type, origin, sensitivity, confidence, '
          'revision, content_hash, state, created_at, updated_at) '
          'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
          [
            'memory-2',
            'fact',
            'v',
            'user',
            'user',
            'normal',
            0.5,
            0,
            'h',
            'active',
            1,
            1,
          ],
        ),
        throwsA(isA<SqliteException>()),
      );
    });
  });

  group('version 8 to version 9 migration', () {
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

    /// Rebuilds the version 8 shape by dropping the version 9 additions.
    Future<void> downgradeToVersion8(AppDatabase database) async {
      await database.customStatement('PRAGMA foreign_keys = OFF');
      await database.customStatement('DROP TABLE IF EXISTS memory_events');
      await database.customStatement('DROP TABLE IF EXISTS memory_links');
      await database.customStatement('DROP TABLE IF EXISTS memory_tags');
      await database.customStatement('DROP TABLE IF EXISTS memory_items');
      await database.customStatement('PRAGMA user_version = 8');
      await database.customStatement('PRAGMA foreign_keys = ON');
    }

    Future<List<String>> tableNames(AppDatabase database) async {
      final rows = await database
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' "
            "AND name IN ('memory_items', 'memory_tags', 'memory_links', "
            "'memory_events') ORDER BY name",
          )
          .get();
      return [for (final row in rows) row.data['name'] as String];
    }

    setUp(() async {
      directory = await Directory.systemTemp.createTemp(
        'latentspace_memory_migration_',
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

    test(
      'upgrades to version 9, preserves every row, adds empty tables',
      () async {
        final createdAt = DateTime.utc(2026, 1, 1, 8);
        final occurredAt = DateTime.utc(2026, 1, 2);

        final versionNine = openDatabase();
        final workspace = await WorkspaceRepository(versionNine.workspaceDao)
            .add(name: 'Workspace', rootUri: 'content://tree/workspace');
        final task = await AgentTaskRepository(versionNine.agentTaskDao)
            .create(userRequest: 'Preserve me', workspaceId: workspace.id);
        await versionNine.notesDao.insertNote(
          NotesCompanion.insert(
            id: 'note-1',
            title: 'Existing note',
            content: 'Existing body',
            createdAt: createdAt,
            updatedAt: createdAt,
          ),
        );
        await versionNine.conversationDao.insertConversation(
          ConversationsCompanion.insert(
            id: 'conversation-1',
            title: const Value('Existing chat'),
            createdAt: createdAt,
            updatedAt: createdAt,
          ),
        );
        await versionNine.conversationDao.insertMessage(
          ConversationMessagesCompanion.insert(
            id: 'message-1',
            conversationId: 'conversation-1',
            sequence: 1,
            role: 'user',
            status: 'completed',
            createdAt: createdAt,
          ),
        );
        await versionNine.scheduleEventDao.insertEvent(
          ScheduleEventsCompanion.insert(
            id: 'event-1',
            title: 'Existing event',
            startAt: createdAt,
            endAt: createdAt.add(const Duration(hours: 1)),
            createdAt: createdAt,
            updatedAt: createdAt,
          ),
        );
        await versionNine.financeCategoryDao.insertCategory(
          FinanceCategoriesCompanion.insert(
            id: 'category-1',
            name: 'Custom category',
            kind: 'expense',
            createdAt: createdAt,
            updatedAt: createdAt,
          ),
        );
        await versionNine.financeTransactionDao.insertTransaction(
          FinanceTransactionsCompanion.insert(
            id: 'transaction-1',
            kind: 'expense',
            amountMinor: 1250,
            currency: 'USD',
            categoryId: const Value('category-1'),
            occurredAt: occurredAt,
            createdAt: createdAt,
            updatedAt: createdAt,
          ),
        );
        await versionNine.financeBudgetDao.insertBudget(
          FinanceBudgetsCompanion.insert(
            id: 'budget-1',
            categoryId: 'category-1',
            amountMinor: 50000,
            currency: 'USD',
            createdAt: createdAt,
            updatedAt: createdAt,
          ),
        );
        await versionNine.domainActionJournalDao.insertEntry(
          DomainActionJournalCompanion.insert(
            id: 'journal-1',
            taskId: task.id,
            domain: 'notes',
            action: 'create',
            targetId: 'note-1',
            expectedStateJson: '{"title":"Existing note"}',
            createdAt: createdAt,
            updatedAt: createdAt,
          ),
        );

        await downgradeToVersion8(versionNine);
        await closeDatabase(versionNine);

        final upgraded = openDatabase();

        final version = await upgraded
            .customSelect('PRAGMA user_version')
            .getSingle();
        expect(version.data['user_version'], 9);

        expect(await upgraded.workspaceDao.findById(workspace.id), isNotNull);
        expect(await upgraded.agentTaskDao.findById(task.id), isNotNull);
        final note = await upgraded.notesDao.findById('note-1');
        expect(note, isNotNull);
        expect(note!.title, 'Existing note');
        expect(note.content, 'Existing body');
        expect(
          await upgraded.conversationDao.findById('conversation-1'),
          isNotNull,
        );
        expect(
          await upgraded.conversationDao.findMessageById('message-1'),
          isNotNull,
        );
        expect(await upgraded.scheduleEventDao.findById('event-1'), isNotNull);
        final category = await upgraded.financeCategoryDao.findById(
          'category-1',
        );
        expect(category, isNotNull);
        expect(category!.name, 'Custom category');
        final transaction = await upgraded.financeTransactionDao.findById(
          'transaction-1',
        );
        expect(transaction, isNotNull);
        expect(transaction!.categoryId, 'category-1');
        final budget = await upgraded.financeBudgetDao.findById('budget-1');
        expect(budget, isNotNull);
        expect(budget!.categoryId, 'category-1');
        final journal = await upgraded.domainActionJournalDao.findById(
          'journal-1',
        );
        expect(journal, isNotNull);
        expect(journal!.targetId, 'note-1');

        final tables = await tableNames(upgraded);
        expect(tables, [
          'memory_events',
          'memory_items',
          'memory_links',
          'memory_tags',
        ]);
        for (final table in tables) {
          final count = await upgraded
              .customSelect('SELECT COUNT(*) AS total FROM $table')
              .getSingle();
          expect(count.data['total'], 0, reason: '$table must start empty');
        }
      },
    );

    test('upgrades an older version 5 database through the chain', () async {
      final createdAt = DateTime.utc(2026, 1, 1, 8);

      final versionNine = openDatabase();
      await versionNine.notesDao.insertNote(
        NotesCompanion.insert(
          id: 'note-old',
          title: 'Old note',
          content: 'Old body',
          createdAt: createdAt,
          updatedAt: createdAt,
        ),
      );

      await versionNine.customStatement('PRAGMA foreign_keys = OFF');
      await versionNine.customStatement('DROP TABLE IF EXISTS memory_events');
      await versionNine.customStatement('DROP TABLE IF EXISTS memory_links');
      await versionNine.customStatement('DROP TABLE IF EXISTS memory_tags');
      await versionNine.customStatement('DROP TABLE IF EXISTS memory_items');
      await downgradeSchemaV8(versionNine);
      await downgradeSchemaV7(versionNine);
      await downgradeSchemaV6(versionNine);
      await versionNine.customStatement('PRAGMA user_version = 5');
      await versionNine.customStatement('PRAGMA foreign_keys = ON');
      await closeDatabase(versionNine);

      final upgraded = openDatabase();

      final version = await upgraded
          .customSelect('PRAGMA user_version')
          .getSingle();
      expect(version.data['user_version'], 9);
      final migrated = await upgraded.notesDao.findById('note-old');
      expect(migrated, isNotNull);
      expect(migrated!.title, 'Old note');
      expect(await tableNames(upgraded), hasLength(4));

      final reminder = RemindersCompanion.insert(
        id: 'reminder-1',
        triggerAt: createdAt,
        createdAt: createdAt,
        updatedAt: createdAt,
      );
      await upgraded.reminderDao.insertReminder(reminder);
      expect(await upgraded.reminderDao.findById('reminder-1'), isNotNull);
    });
  });
}
