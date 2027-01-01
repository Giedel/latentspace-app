import 'package:drift/drift.dart';

import 'conversations_table.dart';
import 'workspaces_table.dart';

/// A single agent task request and its lifecycle state.
///
/// [workspaceLabel] is a snapshot of the workspace name at task creation time
/// so History remains readable even after the workspace is removed. Removing a
/// workspace therefore sets [workspaceId] to null instead of deleting history.
@DataClassName('AgentTask')
@TableIndex(name: 'idx_agent_tasks_status', columns: {#status})
@TableIndex(name: 'idx_agent_tasks_created', columns: {#createdAt})
class AgentTasks extends Table {
  TextColumn get id => text()();

  TextColumn get workspaceId => text().nullable().references(
    Workspaces,
    #id,
    onDelete: KeyAction.setNull,
  )();

  TextColumn get workspaceLabel => text().nullable()();

  /// Conversation that started the task, when the task was initiated from
  /// Chat. Deleting a conversation sets this link to null and keeps the task
  /// audit record intact.
  TextColumn get conversationId => text().nullable().references(
    Conversations,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// Conversation messages that belong to this task, when it started from
  /// Chat.
  ///
  /// Plain ids without a foreign key: the task must outlive message state
  /// changes, and cleanup validates ownership before deleting anything.
  TextColumn get userMessageId => text().nullable()();

  TextColumn get assistantMessageId => text().nullable()();

  TextColumn get title => text().nullable()();

  TextColumn get userRequest => text()();

  /// One of the values in `AgentTaskStatus`.
  TextColumn get status => text().withDefault(const Constant('queued'))();

  IntColumn get attemptCount => integer().withDefault(const Constant(1))();

  /// One of the values in `AgentValidationStatus`.
  TextColumn get validationStatus =>
      text().withDefault(const Constant('not_required'))();

  /// One of the values in `GoalOutcome`, written together with the status
  /// completed or failed. Null for every other task, and for one from before this
  /// column.
  TextColumn get goalOutcome => text().nullable()();

  TextColumn get resultPayload => text().nullable()();

  TextColumn get errorDetails => text().nullable()();

  DateTimeColumn get createdAt => dateTime()();

  DateTimeColumn get startedAt => dateTime().nullable()();

  DateTimeColumn get completedAt => dateTime().nullable()();

  DateTimeColumn get validatedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
