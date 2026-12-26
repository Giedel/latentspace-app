import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../ai/agent/agent_status.dart';
import '../app_database.dart';
import '../daos/agent_task_dao.dart';

/// Coordinates creation and lifecycle transitions for agent tasks.
class AgentTaskRepository {
  AgentTaskRepository(this._dao, {Uuid? uuid}) : _uuid = uuid ?? const Uuid();

  final AgentTaskDao _dao;
  final Uuid _uuid;

  Future<AgentTask> create({
    required String userRequest,
    String? workspaceId,
    String? workspaceLabel,
    String? conversationId,
    String? title,
    String? id,
    String? userMessageId,
    String? assistantMessageId,
  }) async {
    final trimmed = userRequest.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(
        userRequest,
        'userRequest',
        'Task request must not be empty',
      );
    }
    final taskId = id ?? _uuid.v4();
    final now = DateTime.now();
    await _dao.insertTask(
      AgentTasksCompanion.insert(
        id: taskId,
        workspaceId: Value(workspaceId),
        workspaceLabel: Value(workspaceLabel),
        conversationId: Value(conversationId),
        title: Value(title),
        userMessageId: Value(userMessageId),
        assistantMessageId: Value(assistantMessageId),
        userRequest: trimmed,
        status: const Value(AgentTaskStatus.queued),
        createdAt: now,
      ),
    );
    final created = await _dao.findById(taskId);
    if (created == null) {
      throw StateError('Failed to read back created task $taskId');
    }
    return created;
  }

  Future<AgentTask?> findById(String id) => _dao.findById(id);

  Stream<AgentTask?> watchById(String id) => _dao.watchById(id);

  Stream<List<AgentTask>> watchTasks({Set<String>? statuses}) =>
      _dao.watchTasks(statuses: statuses);

  Future<List<AgentTask>> getByStatuses(Iterable<String> statuses) =>
      _dao.getByStatuses(statuses);

  Future<AgentTask?> findActiveTask() => _dao.findActiveTask();

  Future<bool> markRunning(
    String id, {
    DateTime? startedAt,
    bool onlyIfActive = false,
  }) async {
    final rows = await _dao.updateStatus(
      id,
      AgentTaskStatus.running,
      startedAt: startedAt ?? DateTime.now(),
      onlyIfStatusIn: onlyIfActive ? AgentTaskStatus.active : null,
    );
    return rows > 0;
  }

  Future<bool> markWaitingPermission(
    String id, {
    bool onlyIfActive = false,
  }) async {
    final rows = await _dao.updateStatus(
      id,
      AgentTaskStatus.waitingPermission,
      onlyIfStatusIn: onlyIfActive ? AgentTaskStatus.active : null,
    );
    return rows > 0;
  }

  /// Marks [id] as completed and saves [resultPayload] and [completedAt] in a
  /// single atomic database update.
  Future<bool> markCompleted(
    String id, {
    String? resultPayload,
    DateTime? completedAt,
    bool onlyIfActive = false,
  }) async {
    final rows = await _dao.updateStatus(
      id,
      AgentTaskStatus.completed,
      resultPayload: resultPayload,
      completedAt: completedAt ?? DateTime.now(),
      onlyIfStatusIn: onlyIfActive ? AgentTaskStatus.active : null,
    );
    return rows > 0;
  }

  Future<bool> markFailed(
    String id, {
    required String errorDetails,
    DateTime? completedAt,
    bool onlyIfActive = false,
  }) async {
    final rows = await _dao.updateStatus(
      id,
      AgentTaskStatus.failed,
      errorDetails: errorDetails,
      completedAt: completedAt ?? DateTime.now(),
      onlyIfStatusIn: onlyIfActive ? AgentTaskStatus.active : null,
    );
    return rows > 0;
  }

  /// Marks a task cancelled.
  ///
  /// A completed task is terminal and can never be cancelled: completion is
  /// the point after which its actions are final. When [onlyIfActive] is true
  /// only queued/running/waiting tasks may change; otherwise every status
  /// except `completed` is allowed.
  Future<bool> markCancelled(
    String id, {
    DateTime? completedAt,
    bool onlyIfActive = false,
  }) async {
    final allowed = onlyIfActive
        ? AgentTaskStatus.active
        : AgentTaskStatus.all.difference({AgentTaskStatus.completed});
    final rows = await _dao.updateStatus(
      id,
      AgentTaskStatus.cancelled,
      completedAt: completedAt ?? DateTime.now(),
      onlyIfStatusIn: allowed,
    );
    return rows > 0;
  }

  Future<bool> markInterrupted(
    String id, {
    required String errorDetails,
    DateTime? completedAt,
    bool onlyIfActive = false,
  }) async {
    final rows = await _dao.updateStatus(
      id,
      AgentTaskStatus.interrupted,
      errorDetails: errorDetails,
      completedAt: completedAt ?? DateTime.now(),
      onlyIfStatusIn: onlyIfActive ? AgentTaskStatus.active : null,
    );
    return rows > 0;
  }

  Future<int> incrementAttempt(String id) => _dao.incrementAttempt(id);

  Future<bool> setValidationStatus(
    String id,
    String status, {
    DateTime? validatedAt,
  }) async {
    if (!AgentValidationStatus.all.contains(status)) {
      throw ArgumentError.value(status, 'status', 'Unknown validation status');
    }
    final rows = await _dao.setValidationStatus(
      id,
      status,
      validatedAt: validatedAt ?? DateTime.now(),
    );
    return rows > 0;
  }

  /// Deletes a task and all related events, tool calls, artifacts, and
  /// snapshots via foreign-key cascades.
  Future<int> delete(String id) => _dao.deleteTask(id);
}
