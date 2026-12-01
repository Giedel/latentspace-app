import 'package:drift/drift.dart';

import 'agent_tasks_table.dart';

/// A single tool invocation made while executing an agent task.
///
/// Every call records its risk classification and permission decision so the
/// activity timeline can show exactly what the agent attempted and whether the
/// user allowed it.
@DataClassName('AgentToolCall')
@TableIndex(name: 'idx_agent_tool_calls_task', columns: {#taskId})
class AgentToolCalls extends Table {
  TextColumn get id => text()();

  TextColumn get taskId =>
      text().references(AgentTasks, #id, onDelete: KeyAction.cascade)();

  IntColumn get attemptNumber => integer().withDefault(const Constant(1))();

  TextColumn get toolName => text()();

  /// JSON-encoded arguments passed to the tool.
  TextColumn get argumentsJson => text()();

  /// JSON-encoded result returned by the tool, null until it completes.
  TextColumn get resultJson => text().nullable()();

  /// One of the values in `ToolRisk`.
  TextColumn get riskLevel => text().withDefault(const Constant('safe'))();

  /// One of the values in `ApprovalState`.
  TextColumn get approvalState =>
      text().withDefault(const Constant('not_required'))();

  TextColumn get errorDetails => text().nullable()();

  DateTimeColumn get startedAt => dateTime()();

  DateTimeColumn get completedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
