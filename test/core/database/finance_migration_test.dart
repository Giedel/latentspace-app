import 'dart:io';

import 'package:drift/drift.dart' show Value, Variable;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/workspace_repository.dart';
import 'package:path/path.dart' as p;

import '../../helpers/schema_v10_downgrade.dart';
import '../../helpers/schema_v8_downgrade.dart';
import '../../helpers/test_database.dart';

void main() {
  const defaultCategories = {
    'Entertainment': 'expense',
    'Groceries': 'expense',
    'Health': 'expense',
    'Housing': 'expense',
    'Other': 'expense',
    'Salary': 'income',
    'Transport': 'expense',
  };

  group('finance schema', () {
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

    test('reports schema version 8', () async {
      final version = await database
          .customSelect('PRAGMA user_version')
          .getSingle();
      expect(version.data['user_version'], 11);
    });

    test('creates the finance categories table', () async {
      final columns = await columnsOf('finance_categories');
      expect(
        columns.keys,
        containsAll([
          'id',
          'name',
          'kind',
          'created_at',
          'updated_at',
          'deleted_at',
        ]),
      );
      expect(columns['id']!['pk'], 1);
      expect(columns['name']!['notnull'], 1);
      expect(columns['kind']!['notnull'], 1);
      expect(columns['created_at']!['notnull'], 1);
      expect(columns['updated_at']!['notnull'], 1);
      expect(columns['deleted_at']!['notnull'], 0);
    });

    test('creates the finance transactions table', () async {
      final columns = await columnsOf('finance_transactions');
      expect(
        columns.keys,
        containsAll([
          'id',
          'kind',
          'amount_minor',
          'currency',
          'category_id',
          'note',
          'occurred_at',
          'created_at',
          'updated_at',
          'deleted_at',
        ]),
      );
      expect(columns['id']!['pk'], 1);
      expect(columns['kind']!['notnull'], 1);
      expect(columns['amount_minor']!['notnull'], 1);
      expect(columns['currency']!['notnull'], 1);
      expect(columns['category_id']!['notnull'], 0);
      expect(columns['note']!['notnull'], 1);
      expect(columns['note']!['dflt_value'], "''");
      expect(columns['occurred_at']!['notnull'], 1);
      expect(columns['deleted_at']!['notnull'], 0);

      final foreignKeys = await database
          .customSelect('PRAGMA foreign_key_list(finance_transactions)')
          .get();
      final byColumn = {
        for (final row in foreignKeys) row.data['from'] as String: row.data,
      };
      expect(byColumn['category_id']!['table'], 'finance_categories');
      expect(byColumn['category_id']!['on_delete'], 'SET NULL');
    });

    test('creates the finance budgets table', () async {
      final columns = await columnsOf('finance_budgets');
      expect(
        columns.keys,
        containsAll([
          'id',
          'category_id',
          'amount_minor',
          'currency',
          'created_at',
          'updated_at',
          'deleted_at',
        ]),
      );
      expect(columns['id']!['pk'], 1);
      expect(columns['category_id']!['notnull'], 1);
      expect(columns['amount_minor']!['notnull'], 1);
      expect(columns['currency']!['notnull'], 1);
      expect(columns['deleted_at']!['notnull'], 0);

      final foreignKeys = await database
          .customSelect('PRAGMA foreign_key_list(finance_budgets)')
          .get();
      final byColumn = {
        for (final row in foreignKeys) row.data['from'] as String: row.data,
      };
      expect(byColumn['category_id']!['table'], 'finance_categories');
    });

    test('creates the finance indexes', () async {
      final indexes = await database
          .customSelect(
            "SELECT name, sql FROM sqlite_master WHERE type = 'index' "
            "AND tbl_name IN ('finance_categories', 'finance_transactions', "
            "'finance_budgets')",
          )
          .get();
      final byName = {
        for (final row in indexes) row.data['name'] as String: row.data['sql'],
      };

      expect(
        byName.keys,
        containsAll([
          'idx_finance_transactions_occurred_at',
          'idx_finance_transactions_category_occurred_at',
          'idx_finance_categories_deleted_at',
          'idx_finance_budgets_deleted_at',
          'idx_finance_budgets_category_active',
        ]),
      );
      expect(byName['idx_finance_budgets_category_active'], contains('UNIQUE'));
      expect(
        byName['idx_finance_budgets_category_active'],
        contains('WHERE deleted_at IS NULL'),
      );
    });

    test('seeds the default categories exactly once', () async {
      final rows = await database
          .customSelect(
            'SELECT name, kind, COUNT(*) AS occurrences '
            'FROM finance_categories GROUP BY name, kind',
          )
          .get();

      expect(rows, hasLength(7));
      expect({
        for (final row in rows) row.data['name']: row.data['kind'],
      }, defaultCategories);
      expect(rows.every((row) => row.data['occurrences'] == 1), isTrue);
    });
  });

  group('version 7 to version 8 migration', () {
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
        'latentspace_finance_migration_',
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
      'upgrades to version 8, preserves every row, and seeds categories',
      () async {
        final createdAt = DateTime.utc(2026, 1, 1, 8);

        final versionEight = openDatabase();
        final workspace = await WorkspaceRepository(versionEight.workspaceDao)
            .add(name: 'Workspace', rootUri: 'content://tree/workspace');
        final task = await AgentTaskRepository(versionEight.agentTaskDao)
            .create(userRequest: 'Preserve me', workspaceId: workspace.id);
        await versionEight.notesDao.insertNote(
          NotesCompanion.insert(
            id: 'note-1',
            title: 'Existing note',
            content: 'Existing body',
            createdAt: createdAt,
            updatedAt: createdAt,
          ),
        );
        await versionEight.conversationDao.insertConversation(
          ConversationsCompanion.insert(
            id: 'conversation-1',
            title: const Value('Existing chat'),
            createdAt: createdAt,
            updatedAt: createdAt,
          ),
        );
        await versionEight.conversationDao.insertMessage(
          ConversationMessagesCompanion.insert(
            id: 'message-1',
            conversationId: 'conversation-1',
            sequence: 1,
            role: 'user',
            status: 'completed',
            createdAt: createdAt,
          ),
        );
        await versionEight.scheduleEventDao.insertEvent(
          ScheduleEventsCompanion.insert(
            id: 'event-1',
            title: 'Existing event',
            startAt: createdAt,
            endAt: createdAt.add(const Duration(hours: 1)),
            createdAt: createdAt,
            updatedAt: createdAt,
          ),
        );
        await versionEight.reminderDao.insertReminder(
          RemindersCompanion.insert(
            id: 'reminder-1',
            title: const Value('Existing reminder'),
            triggerAt: createdAt,
            eventId: const Value('event-1'),
            createdAt: createdAt,
            updatedAt: createdAt,
          ),
        );

        // Rebuild the version 7 shape: the finance tables did not exist yet.
        await versionEight.customStatement('PRAGMA foreign_keys = OFF');
        await downgradeSchemaV10(versionEight);
        await downgradeSchemaV8(versionEight);
        await versionEight.customStatement('PRAGMA user_version = 7');
        await versionEight.customStatement('PRAGMA foreign_keys = ON');
        await closeDatabase(versionEight);

        final upgraded = openDatabase();

        final version = await upgraded
            .customSelect('PRAGMA user_version')
            .getSingle();
        expect(version.data['user_version'], 11);

        expect(await upgraded.workspaceDao.findById(workspace.id), isNotNull);
        expect(await upgraded.agentTaskDao.findById(task.id), isNotNull);
        final note = await upgraded.notesDao.findById('note-1');
        expect(note, isNotNull);
        expect(note!.title, 'Existing note');
        expect(
          await upgraded.conversationDao.findById('conversation-1'),
          isNotNull,
        );
        expect(
          await upgraded.conversationDao.findMessageById('message-1'),
          isNotNull,
        );
        expect(await upgraded.scheduleEventDao.findById('event-1'), isNotNull);
        final reminder = await upgraded.reminderDao.findById('reminder-1');
        expect(reminder, isNotNull);
        expect(reminder!.eventId, 'event-1');

        final categories = await upgraded
            .customSelect(
              'SELECT name, kind, COUNT(*) AS occurrences '
              'FROM finance_categories GROUP BY name, kind',
            )
            .get();
        expect(categories, hasLength(7));
        expect({
          for (final row in categories) row.data['name']: row.data['kind'],
        }, defaultCategories);
        expect(categories.every((row) => row.data['occurrences'] == 1), isTrue);

        final indexes = await upgraded
            .customSelect(
              "SELECT name FROM sqlite_master WHERE type = 'index' "
              "AND tbl_name IN ('finance_categories', 'finance_transactions', "
              "'finance_budgets')",
            )
            .get();
        expect(
          indexes.map((row) => row.data['name']),
          containsAll([
            'idx_finance_transactions_occurred_at',
            'idx_finance_transactions_category_occurred_at',
            'idx_finance_categories_deleted_at',
            'idx_finance_budgets_deleted_at',
            'idx_finance_budgets_category_active',
          ]),
        );

        // The migrated finance tables are usable.
        final categoryId =
            (await upgraded
                        .customSelect(
                          'SELECT id FROM finance_categories LIMIT 1',
                        )
                        .getSingle())
                    .data['id']
                as String;
        await upgraded.customStatement(
          'INSERT INTO finance_transactions '
          '(id, kind, amount_minor, currency, category_id, note, occurred_at, '
          'created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
          [
            'transaction-1',
            'expense',
            1250,
            'USD',
            categoryId,
            'Migrated transaction',
            DateTime.utc(2026, 1, 2).millisecondsSinceEpoch,
            createdAt.millisecondsSinceEpoch,
            createdAt.millisecondsSinceEpoch,
          ],
        );
        await upgraded.customStatement(
          'INSERT INTO finance_budgets '
          '(id, category_id, amount_minor, currency, created_at, updated_at) '
          'VALUES (?, ?, ?, ?, ?, ?)',
          [
            'budget-1',
            categoryId,
            50000,
            'USD',
            createdAt.millisecondsSinceEpoch,
            createdAt.millisecondsSinceEpoch,
          ],
        );
        final migratedTransaction = await upgraded
            .customSelect(
              'SELECT * FROM finance_transactions WHERE id = ?',
              variables: [Variable('transaction-1')],
            )
            .getSingle();
        expect(migratedTransaction.data['category_id'], categoryId);
        final migratedBudget = await upgraded
            .customSelect(
              'SELECT * FROM finance_budgets WHERE id = ?',
              variables: [Variable('budget-1')],
            )
            .getSingle();
        expect(migratedBudget.data['category_id'], categoryId);
      },
    );
  });
}
