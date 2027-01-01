import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'converters/utc_epoch_millis_converter.dart';
import 'daos/agent_event_dao.dart';
import 'daos/agent_task_dao.dart';
import 'daos/agent_tool_call_dao.dart';
import 'daos/conversation_dao.dart';
import 'daos/domain_action_journal_dao.dart';
import 'daos/file_snapshot_dao.dart';
import 'daos/finance_bill_dao.dart';
import 'daos/finance_budget_dao.dart';
import 'daos/finance_category_dao.dart';
import 'daos/finance_goal_dao.dart';
import 'daos/finance_transaction_dao.dart';
import 'daos/memory_event_dao.dart';
import 'daos/memory_item_dao.dart';
import 'daos/memory_link_dao.dart';
import 'daos/memory_tag_dao.dart';
import 'daos/model_dao.dart';
import 'daos/notes_dao.dart';
import 'daos/reminder_dao.dart';
import 'daos/reversal_failure_report_dao.dart';
import 'daos/schedule_event_dao.dart';
import 'daos/settings_dao.dart';
import 'daos/todo_item_dao.dart';
import 'daos/todo_list_dao.dart';
import 'daos/workspace_dao.dart';
import 'tables/agent_events_table.dart';
import 'tables/agent_tasks_table.dart';
import 'tables/agent_tool_calls_table.dart';
import 'tables/app_settings_table.dart';
import 'tables/conversation_messages_table.dart';
import 'tables/conversations_table.dart';
import 'tables/domain_action_journal_table.dart';
import 'tables/file_snapshots_table.dart';
import 'tables/finance_bills_table.dart';
import 'tables/finance_budgets_table.dart';
import 'tables/finance_categories_table.dart';
import 'tables/finance_goals_table.dart';
import 'tables/finance_transactions_table.dart';
import 'tables/local_models_table.dart';
import 'tables/memory_events_table.dart';
import 'tables/memory_items_table.dart';
import 'tables/memory_links_table.dart';
import 'tables/memory_tags_table.dart';
import 'tables/notes_table.dart';
import 'tables/reminders_table.dart';
import 'tables/reversal_failure_report_table.dart';
import 'tables/schedule_events_table.dart';
import 'tables/task_artifacts_table.dart';
import 'tables/todo_items_table.dart';
import 'tables/todo_lists_table.dart';
import 'tables/workspaces_table.dart';

part 'app_database.g.dart';

/// Default categories seeded into every new or migrated database.
///
/// The ids are fixed so seeding is idempotent and later code can rely on a
/// stable identity for a default category.
const List<({String id, String name, String kind})>
_defaultFinanceCategories = [
  (
    id: '00000000-0000-4000-8000-000000000001',
    name: 'Groceries',
    kind: 'expense',
  ),
  (
    id: '00000000-0000-4000-8000-000000000002',
    name: 'Transport',
    kind: 'expense',
  ),
  (
    id: '00000000-0000-4000-8000-000000000003',
    name: 'Housing',
    kind: 'expense',
  ),
  (id: '00000000-0000-4000-8000-000000000004', name: 'Health', kind: 'expense'),
  (
    id: '00000000-0000-4000-8000-000000000005',
    name: 'Entertainment',
    kind: 'expense',
  ),
  (id: '00000000-0000-4000-8000-000000000006', name: 'Salary', kind: 'income'),
  (id: '00000000-0000-4000-8000-000000000007', name: 'Other', kind: 'expense'),
];

/// Central Drift database for LatentSpace.
///
/// Legacy model metadata remains for database compatibility. The required model
/// artifact is managed by the model lifecycle under app-private storage.
@DriftDatabase(
  tables: [
    Workspaces,
    AgentTasks,
    AgentEvents,
    AgentToolCalls,
    TaskArtifacts,
    FileSnapshots,
    LocalModels,
    AppSettings,
    Conversations,
    ConversationMessages,
    Notes,
    DomainActionJournal,
    ReversalFailureReports,
    ScheduleEvents,
    TodoLists,
    TodoItems,
    Reminders,
    FinanceCategories,
    FinanceTransactions,
    FinanceBudgets,
    FinanceBills,
    FinanceGoals,
    MemoryItems,
    MemoryTags,
    MemoryLinks,
    MemoryEvents,
  ],
  daos: [
    WorkspaceDao,
    AgentTaskDao,
    AgentEventDao,
    AgentToolCallDao,
    FileSnapshotDao,
    ModelDao,
    SettingsDao,
    ConversationDao,
    NotesDao,
    DomainActionJournalDao,
    ReversalFailureReportDao,
    ScheduleEventDao,
    TodoItemDao,
    TodoListDao,
    ReminderDao,
    FinanceCategoryDao,
    FinanceTransactionDao,
    FinanceBudgetDao,
    FinanceBillDao,
    FinanceGoalDao,
    MemoryItemDao,
    MemoryTagDao,
    MemoryLinkDao,
    MemoryEventDao,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  /// Opens the on-device database in the application support directory.
  ///
  /// [beforeOpen] runs with that directory while nothing holds the file yet.
  AppDatabase.open({Future<void> Function(Directory support)? beforeOpen})
    : super(_openConnection(beforeOpen));

  static const fileName = 'latentspace.sqlite';
  static const currentSchemaVersion = 11;

  /// Every trigger the app creates. A restore refuses any other, so when one of
  /// these changes, keep the old text here for older backups.
  static const triggers = [_snapshotOrderTrigger, _journalOrderTrigger];

  static const _snapshotOrderTrigger = '''
      CREATE TRIGGER IF NOT EXISTS trg_file_snapshots_creation_order
      AFTER INSERT ON file_snapshots
      FOR EACH ROW
      WHEN NEW.creation_order = 0
      BEGIN
        UPDATE file_snapshots
        SET creation_order = (
          SELECT COALESCE(MAX(creation_order), 0) + 1
          FROM file_snapshots
        )
        WHERE id = NEW.id;
      END
    ''';

  static const _journalOrderTrigger = '''
      CREATE TRIGGER IF NOT EXISTS trg_domain_action_journal_creation_order
      AFTER INSERT ON domain_action_journal
      FOR EACH ROW
      WHEN NEW.creation_order = 0
      BEGIN
        UPDATE domain_action_journal
        SET creation_order = (
          SELECT COALESCE(MAX(creation_order), 0) + 1
          FROM domain_action_journal
        )
        WHERE id = NEW.id;
      END
    ''';

  @override
  int get schemaVersion => currentSchemaVersion;

  @override
  MigrationStrategy get migration {
    return MigrationStrategy(
      onCreate: (m) async {
        await m.createAll();
        await _createSnapshotOrderTrigger();
        await _createJournalOrderTrigger();
        await _createConversationIndexes();
        await _createNotesIndexes();
        await _createJournalIndexes();
        await _createSchedulingIndexes();
        await _createFinanceIndexes();
        await _createMemoryIndexes();
        await _createRedesignIndexes();
        await _seedDefaultFinanceCategories();
      },
      onUpgrade: (m, from, to) async {
        if (from < 2) {
          await m.addColumn(fileSnapshots, fileSnapshots.kind);
        }
        if (from < 3) {
          await m.addColumn(fileSnapshots, fileSnapshots.creationOrder);
          await customStatement('''
            UPDATE file_snapshots
            SET creation_order = (
              SELECT COUNT(*)
              FROM file_snapshots AS older
              WHERE older.rowid <= file_snapshots.rowid
            )
          ''');
          await _createSnapshotOrderTrigger();
        }
        if (from < 4) {
          await m.createTable(conversations);
          await m.createTable(conversationMessages);
          await m.addColumn(agentTasks, agentTasks.conversationId);
          await _createConversationIndexes();
        }
        if (from < 5) {
          await m.createTable(notes);
          await _createNotesIndexes();
        }
        if (from < 6) {
          await m.addColumn(agentTasks, agentTasks.userMessageId);
          await m.addColumn(agentTasks, agentTasks.assistantMessageId);
          await m.addColumn(fileSnapshots, fileSnapshots.action);
          await m.addColumn(fileSnapshots, fileSnapshots.priorExisted);
          await m.addColumn(fileSnapshots, fileSnapshots.expectedExists);
          await m.addColumn(fileSnapshots, fileSnapshots.expectedChecksum);
          await m.createTable(domainActionJournal);
          await m.createTable(reversalFailureReports);
          await _createJournalOrderTrigger();
          await _createJournalIndexes();
        }
        if (from < 7) {
          await m.createTable(scheduleEvents);
          await m.createTable(todoItems);
          await m.createTable(reminders);
          await _createSchedulingIndexes();
        }
        if (from < 8) {
          await m.createTable(financeCategories);
          await m.createTable(financeTransactions);
          await m.createTable(financeBudgets);
          await _createFinanceIndexes();
          await _seedDefaultFinanceCategories();
        }
        if (from < 9) {
          await m.createTable(memoryItems);
          await m.createTable(memoryTags);
          await m.createTable(memoryLinks);
          await m.createTable(memoryEvents);
          await _createMemoryIndexes();
        }
        if (from < 10) {
          await m.createTable(todoLists);
          await m.createTable(financeBills);
          await m.createTable(financeGoals);
          // An older database just got these tables above, with every column.
          if (from >= 5) {
            await m.addColumn(notes, notes.richContent);
            await m.addColumn(notes, notes.pinnedAt);
          }
          if (from >= 7) {
            await m.addColumn(scheduleEvents, scheduleEvents.allDay);
            await m.addColumn(scheduleEvents, scheduleEvents.color);
            await m.addColumn(todoItems, todoItems.listId);
          }
          await _createRedesignIndexes();
        }
        if (from < 11) {
          await m.addColumn(agentTasks, agentTasks.goalOutcome);
        }
      },
      beforeOpen: (details) async {
        await customStatement('PRAGMA foreign_keys = ON');
        await customStatement('PRAGMA busy_timeout = 5000');
      },
    );
  }

  Future<void> _createSnapshotOrderTrigger() =>
      customStatement(_snapshotOrderTrigger);

  Future<void> _createNotesIndexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_notes_updated_at ON notes (updated_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_notes_deleted_at ON notes (deleted_at)',
    );
  }

  Future<void> _createSchedulingIndexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_schedule_events_start_at '
      'ON schedule_events (start_at) WHERE deleted_at IS NULL',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_schedule_events_deleted_at '
      'ON schedule_events (deleted_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_todo_items_due_at '
      'ON todo_items (due_at) WHERE deleted_at IS NULL',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_todo_items_deleted_at '
      'ON todo_items (deleted_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_reminders_trigger_at '
      'ON reminders (trigger_at) '
      'WHERE delivered_at IS NULL AND deleted_at IS NULL',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_reminders_event_id '
      'ON reminders (event_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_reminders_todo_id '
      'ON reminders (todo_id)',
    );
  }

  Future<void> _createFinanceIndexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_finance_transactions_occurred_at '
      'ON finance_transactions (occurred_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS '
      'idx_finance_transactions_category_occurred_at '
      'ON finance_transactions (category_id, occurred_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_finance_categories_deleted_at '
      'ON finance_categories (deleted_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_finance_budgets_deleted_at '
      'ON finance_budgets (deleted_at)',
    );
    await customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_finance_budgets_category_active '
      'ON finance_budgets (category_id) WHERE deleted_at IS NULL',
    );
  }

  Future<void> _createMemoryIndexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS '
      'idx_memory_items_state_sensitivity_updated_at '
      'ON memory_items (state, sensitivity, updated_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_memory_items_kind_state '
      'ON memory_items (kind, state)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_memory_items_source_type_source_id '
      'ON memory_items (source_type, source_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_memory_items_memory_key_active '
      'ON memory_items (memory_key) WHERE deleted_at IS NULL',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_memory_items_content_hash_active '
      'ON memory_items (content_hash) WHERE deleted_at IS NULL',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_memory_tags_tag_memory_id '
      'ON memory_tags (tag, memory_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_memory_links_target_type_target_id '
      'ON memory_links (target_type, target_id)',
    );
  }

  /// Indexes of the tables and columns added in version 10.
  Future<void> _createRedesignIndexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_todo_items_list_id '
      'ON todo_items (list_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_todo_lists_deleted_at '
      'ON todo_lists (deleted_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_finance_bills_next_due_on '
      'ON finance_bills (next_due_on) WHERE deleted_at IS NULL',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_finance_bills_deleted_at '
      'ON finance_bills (deleted_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_finance_goals_deleted_at '
      'ON finance_goals (deleted_at)',
    );
  }

  /// Inserts the default categories once. Fixed ids make the seed idempotent,
  /// so a re-run can never duplicate a default category.
  Future<void> _seedDefaultFinanceCategories() async {
    final now = toUtcEpochMillis(DateTime.now());
    for (final category in _defaultFinanceCategories) {
      await customStatement(
        'INSERT OR IGNORE INTO finance_categories '
        '(id, name, kind, created_at, updated_at) VALUES (?, ?, ?, ?, ?)',
        [category.id, category.name, category.kind, now, now],
      );
    }
  }

  Future<void> _createJournalOrderTrigger() =>
      customStatement(_journalOrderTrigger);

  Future<void> _createJournalIndexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_domain_action_journal_task '
      'ON domain_action_journal (task_id, creation_order)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_domain_action_journal_status '
      'ON domain_action_journal (status)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_reversal_failure_reports_created '
      'ON reversal_failure_reports (created_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_reversal_failure_reports_task '
      'ON reversal_failure_reports (task_id)',
    );
  }

  Future<void> _createConversationIndexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS '
      'idx_conversation_messages_conversation_id '
      'ON conversation_messages (conversation_id)',
    );
    await customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS '
      'idx_conversation_messages_conversation_sequence '
      'ON conversation_messages (conversation_id, sequence)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_conversation_messages_created_at '
      'ON conversation_messages (created_at)',
    );
  }

  static QueryExecutor _openConnection(
    Future<void> Function(Directory support)? beforeOpen,
  ) {
    return LazyDatabase(() async {
      final directory = await getApplicationSupportDirectory();
      await beforeOpen?.call(directory);
      final file = File(p.join(directory.path, fileName));
      return NativeDatabase.createInBackground(
        file,
        setup: (db) {
          db.execute('PRAGMA journal_mode = WAL;');
          db.execute('PRAGMA synchronous = NORMAL;');
        },
      );
    });
  }
}
