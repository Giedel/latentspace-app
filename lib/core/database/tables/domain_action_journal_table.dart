import 'package:drift/drift.dart';

import 'agent_tasks_table.dart';

/// One domain action recorded for a task so it can be reversed later.
///
/// Rows are written in the same transaction as the domain mutation they
/// describe. A row protects its task from deletion through
/// [KeyAction.restrict] until it has been reversed or converted into a
/// [ReversalFailureReports] record.
@DataClassName('DomainActionJournalEntry')
@TableIndex(
  name: 'idx_domain_action_journal_task',
  columns: {#taskId, #creationOrder},
)
@TableIndex(name: 'idx_domain_action_journal_status', columns: {#status})
class DomainActionJournal extends Table {
  TextColumn get id => text()();

  TextColumn get taskId => text().references(
    AgentTasks,
    #id,
    onDelete: KeyAction.restrict,
  )();

  TextColumn get toolCallId => text().nullable()();

  /// Domain that owns the reversed action, for example `notes`.
  TextColumn get domain => text()();

  /// Domain action, for example `create`, `update`, or `delete`.
  TextColumn get action => text()();

  /// Primary key of the affected domain record.
  TextColumn get targetId => text()();

  /// State before the action, JSON encoded. Null for a create.
  TextColumn get priorStateJson => text().nullable()();

  /// State the action produced, JSON encoded, used to detect newer changes.
  TextColumn get expectedStateJson => text()();

  /// One of `pending`, `reversing`, `failed`, or `skipped`.
  TextColumn get status => text()
      .withDefault(const Constant('pending'))
      .check(
        const CustomExpression<bool>(
          "status IN ('pending', 'reversing', 'failed', 'skipped')",
        ),
      )();

  IntColumn get attempts => integer().withDefault(const Constant(0))();

  /// Monotonic insertion sequence assigned by SQLite, used to reverse
  /// newest-first deterministically.
  IntColumn get creationOrder => integer().withDefault(const Constant(0))();

  DateTimeColumn get createdAt => dateTime()();

  DateTimeColumn get updatedAt => dateTime()();

  DateTimeColumn get resolvedAt => dateTime().nullable()();

  TextColumn get errorDetails => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
