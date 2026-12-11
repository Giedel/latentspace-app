import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables/agent_tool_calls_table.dart';

part 'agent_tool_call_dao.g.dart';

@DriftAccessor(tables: [AgentToolCalls])
class AgentToolCallDao extends DatabaseAccessor<AppDatabase>
    with _$AgentToolCallDaoMixin {
  AgentToolCallDao(super.db);

  Future<void> insertToolCall(AgentToolCallsCompanion call) {
    return into(agentToolCalls).insert(call);
  }

  Future<AgentToolCall?> findById(String id) {
    return (select(
      agentToolCalls,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  Future<List<AgentToolCall>> getForTask(String taskId) {
    return (select(agentToolCalls)
          ..where((t) => t.taskId.equals(taskId))
          ..orderBy([(t) => OrderingTerm.asc(t.startedAt)]))
        .get();
  }

  Stream<List<AgentToolCall>> watchForTask(String taskId) {
    return (select(agentToolCalls)
          ..where((t) => t.taskId.equals(taskId))
          ..orderBy([(t) => OrderingTerm.asc(t.startedAt)]))
        .watch();
  }

  Future<int> setApprovalState(String id, String approvalState) {
    return (update(agentToolCalls)..where((t) => t.id.equals(id))).write(
      AgentToolCallsCompanion(approvalState: Value(approvalState)),
    );
  }

  Future<int> complete(
    String id, {
    String? resultJson,
    String? errorDetails,
    DateTime? completedAt,
  }) {
    return (update(agentToolCalls)..where((t) => t.id.equals(id))).write(
      AgentToolCallsCompanion(
        resultJson: resultJson == null
            ? const Value.absent()
            : Value(resultJson),
        errorDetails: errorDetails == null
            ? const Value.absent()
            : Value(errorDetails),
        completedAt: Value(completedAt ?? DateTime.now()),
      ),
    );
  }
}
