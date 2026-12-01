import 'package:drift/drift.dart';

import 'agent_tasks_table.dart';

/// Observable milestones emitted during agent execution.
///
/// Only real milestones are stored here (tasks, tool calls, permission prompts,
/// completion). Token streams and hidden model reasoning are never persisted.
@DataClassName('AgentEvent')
@TableIndex(
  name: 'idx_agent_events_task_sequence',
  columns: {#taskId, #attemptNumber, #sequence},
)
class AgentEvents extends Table {
  TextColumn get id => text()();

  TextColumn get taskId =>
      text().references(AgentTasks, #id, onDelete: KeyAction.cascade)();

  IntColumn get attemptNumber => integer().withDefault(const Constant(1))();

  /// Monotonic per task/attempt ordering of events.
  IntColumn get sequence => integer()();

  TextColumn get eventType => text()();

  TextColumn get description => text()();

  /// One of the values in `AgentEventStatus`.
  TextColumn get status => text().withDefault(const Constant('running'))();

  /// Optional link to the tool call this event describes.
  TextColumn get toolCallId => text().nullable()();

  /// Optional structured metadata encoded as JSON.
  TextColumn get metadataJson => text().nullable()();

  DateTimeColumn get startedAt => dateTime()();

  DateTimeColumn get completedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
