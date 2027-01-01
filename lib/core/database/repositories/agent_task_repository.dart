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

  Future<bool> markRunning(String id, {DateTime? startedAt}) => _enter(
    id,
    AgentTaskStatus.running,
    startedAt: startedAt ?? DateTime.now(),
  );

  Future<bool> markWaitingPermission(String id) =>
      _enter(id, AgentTaskStatus.waitingPermission);

  /// Marks [id] as completed and saves everything else in the same database
  /// update, so no completed task can be without a [goalOutcome].
  Future<bool> markCompleted(
    String id, {
    required GoalOutcome goalOutcome,
    String? resultPayload,
    DateTime? completedAt,
  }) => _enter(
    id,
    AgentTaskStatus.completed,
    goalOutcome: goalOutcome,
    resultPayload: resultPayload,
    completedAt: completedAt ?? DateTime.now(),
  );

  /// [resultPayload] is what the assistant still said, if anything.
  Future<bool> markFailed(
    String id, {
    required GoalOutcome goalOutcome,
    required String errorDetails,
    String? resultPayload,
    DateTime? completedAt,
  }) => _enter(
    id,
    AgentTaskStatus.failed,
    goalOutcome: goalOutcome,
    resultPayload: resultPayload,
    errorDetails: errorDetails,
    completedAt: completedAt ?? DateTime.now(),
  );

  Future<bool> markCancelled(String id, {DateTime? completedAt}) => _enter(
    id,
    AgentTaskStatus.cancelled,
    completedAt: completedAt ?? DateTime.now(),
  );

  Future<bool> markInterrupted(
    String id, {
    required String errorDetails,
    DateTime? completedAt,
  }) => _enter(
    id,
    AgentTaskStatus.interrupted,
    errorDetails: errorDetails,
    completedAt: completedAt ?? DateTime.now(),
  );

  /// Changes the status in one update, only from a state that allows it.
  ///
  /// Returns false, and changes nothing, when the task is in another state,
  /// for example because it was cancelled at the same moment.
  Future<bool> _enter(
    String id,
    String status, {
    GoalOutcome? goalOutcome,
    String? resultPayload,
    String? errorDetails,
    DateTime? startedAt,
    DateTime? completedAt,
  }) async {
    final rows = await _dao.updateStatus(
      id,
      status,
      goalOutcome: goalOutcome?.wire,
      resultPayload: resultPayload,
      errorDetails: errorDetails,
      startedAt: startedAt,
      completedAt: completedAt,
      onlyIfStatusIn: AgentTaskStatus.before(status),
    );
    return rows > 0;
  }

  Future<int> incrementAttempt(String id) => _dao.incrementAttempt(id);

  Future<bool> setValidationStatus(
    String id,
    String status, {
    DateTime? validatedAt,
  }) async {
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
