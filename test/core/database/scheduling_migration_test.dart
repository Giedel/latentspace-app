import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/workspace_repository.dart';
import 'package:path/path.dart' as p;

import '../../helpers/schema_v10_downgrade.dart';
import '../../helpers/schema_v7_downgrade.dart';
import '../../helpers/test_database.dart';

void main() {
  group('scheduling schema', () {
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

    test('reports schema version 7', () async {
      final version = await database
          .customSelect('PRAGMA user_version')
          .getSingle();
      expect(version.data['user_version'], 10);
    });

    test('creates the schedule events table', () async {
      final columns = await columnsOf('schedule_events');
      expect(
        columns.keys,
        containsAll([
          'id',
          'title',
          'description',
          'location',
          'start_at',
          'end_at',
          'recurrence_rule',
          'created_at',
          'updated_at',
          'deleted_at',
        ]),
      );
      expect(columns['id']!['pk'], 1);
      expect(columns['title']!['notnull'], 1);
      expect(columns['start_at']!['notnull'], 1);
      expect(columns['end_at']!['notnull'], 1);
      expect(columns['description']!['notnull'], 0);
      expect(columns['location']!['notnull'], 0);
      expect(columns['recurrence_rule']!['notnull'], 0);
      expect(columns['deleted_at']!['notnull'], 0);
    });

    test('creates the todo items table', () async {
      final columns = await columnsOf('todo_items');
      expect(
        columns.keys,
        containsAll([
          'id',
          'title',
          'details',
          'due_at',
          'completed_at',
          'created_at',
          'updated_at',
          'deleted_at',
        ]),
      );
      expect(columns['id']!['pk'], 1);
      expect(columns['title']!['notnull'], 1);
      expect(columns['due_at']!['notnull'], 0);
      expect(columns['completed_at']!['notnull'], 0);
    });

    test(
      'creates the reminders table with links to events and todos',
      () async {
        final columns = await columnsOf('reminders');
        expect(
          columns.keys,
          containsAll([
            'id',
            'title',
            'trigger_at',
            'event_id',
            'todo_id',
            'delivered_at',
            'created_at',
            'updated_at',
            'deleted_at',
          ]),
        );
        expect(columns['id']!['pk'], 1);
        expect(columns['trigger_at']!['notnull'], 1);
        expect(columns['title']!['notnull'], 0);
        expect(columns['event_id']!['notnull'], 0);
        expect(columns['todo_id']!['notnull'], 0);
        expect(columns['delivered_at']!['notnull'], 0);

        final foreignKeys = await database
            .customSelect('PRAGMA foreign_key_list(reminders)')
            .get();
        final byColumn = {
          for (final row in foreignKeys)
            row.data['from'] as String: row.data['table'] as String,
        };
        expect(byColumn['event_id'], 'schedule_events');
        expect(byColumn['todo_id'], 'todo_items');
      },
    );

    test('creates the scheduling indexes', () async {
      final indexes = await database
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'index' "
            "AND tbl_name IN ('schedule_events', 'todo_items', 'reminders')",
          )
          .get();

      expect(
        indexes.map((row) => row.data['name']),
        containsAll([
          'idx_schedule_events_start_at',
          'idx_schedule_events_deleted_at',
          'idx_todo_items_due_at',
          'idx_todo_items_deleted_at',
          'idx_reminders_trigger_at',
          'idx_reminders_event_id',
          'idx_reminders_todo_id',
        ]),
      );
    });
  });

  group('version 6 to version 7 migration', () {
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
        'latentspace_scheduling_migration_',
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
      'upgrades to version 7, preserves data, and adds usable tables',
      () async {
        final createdAt = DateTime.utc(2026, 1, 1, 8);

        final versionSeven = openDatabase();
        final workspace = await WorkspaceRepository(versionSeven.workspaceDao)
            .add(name: 'Workspace', rootUri: 'content://tree/workspace');
        final task = await AgentTaskRepository(versionSeven.agentTaskDao)
            .create(userRequest: 'Preserve me', workspaceId: workspace.id);
        await versionSeven.notesDao.insertNote(
          NotesCompanion.insert(
            id: 'note-1',
            title: 'Existing note',
            content: 'Existing body',
            createdAt: createdAt,
            updatedAt: createdAt,
          ),
        );
        await versionSeven.conversationDao.insertConversation(
          ConversationsCompanion.insert(
            id: 'conversation-1',
            title: const Value('Existing chat'),
            createdAt: createdAt,
            updatedAt: createdAt,
          ),
        );
        await versionSeven.conversationDao.insertMessage(
          ConversationMessagesCompanion.insert(
            id: 'message-1',
            conversationId: 'conversation-1',
            sequence: 1,
            role: 'user',
            status: 'completed',
            createdAt: createdAt,
          ),
        );

        // Rebuild the version 6 shape: the scheduling tables did not exist yet.
        await versionSeven.customStatement('PRAGMA foreign_keys = OFF');
        await downgradeSchemaV10(versionSeven);
        await downgradeSchemaV7(versionSeven);
        await versionSeven.customStatement('PRAGMA user_version = 6');
        await versionSeven.customStatement('PRAGMA foreign_keys = ON');
        await closeDatabase(versionSeven);

        final upgraded = openDatabase();

        final version = await upgraded
            .customSelect('PRAGMA user_version')
            .getSingle();
        expect(version.data['user_version'], 10);

        expect(await upgraded.workspaceDao.findById(workspace.id), isNotNull);
        expect(await upgraded.agentTaskDao.findById(task.id), isNotNull);

        final note = await upgraded.notesDao.findById('note-1');
        expect(note, isNotNull);
        expect(note!.title, 'Existing note');
        expect(note.content, 'Existing body');
        expect(note.createdAt.isAtSameMomentAs(createdAt), isTrue);

        expect(
          await upgraded.conversationDao.findById('conversation-1'),
          isNotNull,
        );
        expect(
          await upgraded.conversationDao.findMessageById('message-1'),
          isNotNull,
        );

        final indexes = await upgraded
            .customSelect(
              "SELECT name FROM sqlite_master WHERE type = 'index' "
              "AND tbl_name IN ('schedule_events', 'todo_items', 'reminders')",
            )
            .get();
        expect(
          indexes.map((row) => row.data['name']),
          contains('idx_reminders_trigger_at'),
        );

        // The new tables are usable on the migrated database.
        await upgraded.scheduleEventDao.insertEvent(
          ScheduleEventsCompanion.insert(
            id: 'event-1',
            title: 'Migrated event',
            startAt: createdAt,
            endAt: createdAt.add(const Duration(hours: 1)),
            createdAt: createdAt,
            updatedAt: createdAt,
          ),
        );
        await upgraded.todoItemDao.insertTodo(
          TodoItemsCompanion.insert(
            id: 'todo-1',
            title: 'Migrated todo',
            createdAt: createdAt,
            updatedAt: createdAt,
          ),
        );
        await upgraded.reminderDao.insertReminder(
          RemindersCompanion.insert(
            id: 'reminder-1',
            title: const Value('Migrated reminder'),
            triggerAt: createdAt,
            todoId: const Value('todo-1'),
            createdAt: createdAt,
            updatedAt: createdAt,
          ),
        );

        expect(await upgraded.scheduleEventDao.findById('event-1'), isNotNull);
        expect(await upgraded.todoItemDao.findById('todo-1'), isNotNull);
        final reminder = await upgraded.reminderDao.findById('reminder-1');
        expect(reminder, isNotNull);
        expect(reminder!.todoId, 'todo-1');
      },
    );
  });
}
