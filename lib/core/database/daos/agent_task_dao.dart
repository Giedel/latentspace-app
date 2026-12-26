import 'package:drift/drift.dart';

import '../../ai/agent/agent_status.dart';
import '../app_database.dart';
import '../tables/agent_tasks_table.dart';

part 'agent_task_dao.g.dart';

@DriftAccessor(tables: [AgentTasks])
class AgentTaskDao extends DatabaseAccessor<AppDatabase>
    with _$AgentTaskDaoMixin {
  AgentTaskDao(super.db);

  Future<void> insertTask(AgentTasksCompanion task) {
    final status = task.status.present
        ? task.status.value
        : AgentTaskStatus.queued;
    if (!AgentTaskStatus.all.contains(status)) {
      throw ArgumentError.value(status, 'status', 'Unknown task status');
    }
    return into(agentTasks).insert(task);
  }

  Future<AgentTask?> findById(String id) {
    return (select(
      agentTasks,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  Stream<AgentTask?> watchById(String id) {
    return (select(
      agentTasks,
    )..where((t) => t.id.equals(id))).watchSingleOrNull();
  }

  Stream<List<AgentTask>> watchTasks({Set<String>? statuses}) {
    final query = select(agentTasks)
      ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]);
    if (statuses != null && statuses.isNotEmpty) {
      query.where((t) => t.status.isIn(statuses.toList()));
    }
    return query.watch();
  }

  Future<List<AgentTask>> getByStatuses(Iterable<String> statuses) {
    return (select(agentTasks)
          ..where((t) => t.status.isIn(statuses.toList()))
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
        .get();
  }

  /// Returns the task currently occupying the single active slot, if any.
  Future<AgentTask?> findActiveTask() {
    return (select(agentTasks)
          ..where((t) => t.status.isIn(AgentTaskStatus.active.toList()))
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
          ..limit(1))
        .getSingleOrNull();
  }

  /// Other tasks that reference [messageId] as their user or assistant message.
  ///
  /// The task named by [excludingTaskId] is omitted so its own links never
  /// count as a conflict.
  Future<List<AgentTask>> findTasksReferencingMessage(
    String messageId, {
    required String excludingTaskId,
  }) {
    return (select(agentTasks)..where(
          (t) =>
              t.id.equals(excludingTaskId).not() &
              (t.userMessageId.equals(messageId) |
                  t.assistantMessageId.equals(messageId)),
        ))
        .get();
  }

  Future<int> updateStatus(
    String id,
    String status, {
    String? resultPayload,
    String? errorDetails,
    DateTime? startedAt,
    DateTime? completedAt,
    Set<String>? onlyIfStatusIn,
  }) {
    if (!AgentTaskStatus.all.contains(status)) {
      throw ArgumentError.value(status, 'status', 'Unknown task status');
    }
    final query = update(agentTasks)
      ..where((t) {
        final idMatches = t.id.equals(id);
        if (onlyIfStatusIn == null || onlyIfStatusIn.isEmpty) {
          return idMatches;
        }
        return idMatches & t.status.isIn(onlyIfStatusIn.toList());
      });
    return query.write(
      AgentTasksCompanion(
        status: Value(status),
        resultPayload: resultPayload == null
            ? const Value.absent()
            : Value(resultPayload),
        errorDetails: errorDetails == null
            ? const Value.absent()
            : Value(errorDetails),
        startedAt: startedAt == null ? const Value.absent() : Value(startedAt),
        completedAt: completedAt == null
            ? const Value.absent()
            : Value(completedAt),
      ),
    );
  }

  Future<int> setResult(String id, String resultPayload) {
    return (update(agentTasks)..where((t) => t.id.equals(id))).write(
      AgentTasksCompanion(resultPayload: Value(resultPayload)),
    );
  }

  Future<int> incrementAttempt(String id) async {
    final task = await findById(id);
    if (task == null) return 0;
    return (update(agentTasks)..where((t) => t.id.equals(id))).write(
      AgentTasksCompanion(attemptCount: Value(task.attemptCount + 1)),
    );
  }

  Future<int> setValidationStatus(
    String id,
    String status, {
    DateTime? validatedAt,
  }) {
    if (!AgentValidationStatus.all.contains(status)) {
      throw ArgumentError.value(status, 'status', 'Unknown validation status');
    }
    return (update(agentTasks)..where((t) => t.id.equals(id))).write(
      AgentTasksCompanion(
        validationStatus: Value(status),
        validatedAt: validatedAt == null
            ? const Value.absent()
            : Value(validatedAt),
      ),
    );
  }

  /// Deletes a task. Related events, tool calls, artifacts, and snapshots are
  /// removed by foreign-key cascades.
  Future<int> deleteTask(String id) {
    return (delete(agentTasks)..where((t) => t.id.equals(id))).go();
  }
}
