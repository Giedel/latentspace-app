import 'package:drift/drift.dart';

/// Minimal durable record of an action that could not be reversed.
///
/// It deliberately has no foreign key to `agent_tasks` or `conversations`: it
/// must survive deletion of the cancelled task and its interaction history.
/// It stores correlation ids and a fixed, safe reason only - never note or
/// conversation content, tool arguments, or stack traces.
@DataClassName('ReversalFailureReport')
@TableIndex(
  name: 'idx_reversal_failure_reports_created',
  columns: {#createdAt},
)
@TableIndex(name: 'idx_reversal_failure_reports_task', columns: {#taskId})
class ReversalFailureReports extends Table {
  TextColumn get id => text()();

  /// Correlation id of the original task. Intentionally not a foreign key.
  TextColumn get taskId => text()();

  /// Correlation id of the conversation. Intentionally not a foreign key.
  TextColumn get conversationId => text().nullable()();

  TextColumn get domain => text()();

  TextColumn get action => text()();

  TextColumn get targetId => text()();

  /// `failed`, `skipped`, or `unresolved`.
  TextColumn get outcome => text()();

  /// Fixed machine-readable category, never raw exception text.
  TextColumn get reasonCode => text()();

  /// Capped, user-safe explanation.
  TextColumn get safeMessage => text().withLength(min: 1, max: 200)();

  DateTimeColumn get createdAt => dateTime()();

  DateTimeColumn get resolvedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
