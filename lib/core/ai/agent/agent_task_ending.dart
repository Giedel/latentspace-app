import '../../database/app_database.dart';
import '../../database/repositories/agent_event_repository.dart';
import '../../database/repositories/agent_task_repository.dart';
import 'agent_response.dart';
import 'agent_runner_models.dart';
import 'agent_status.dart';
import 'cancellation_manager.dart';

/// Stores how a task ended, exactly once.
///
/// Two endings can compete, such as an answer and a cancellation. The first one
/// stored wins, and the other call returns that result.
class AgentTaskEnding {
  AgentTaskEnding({
    required AgentTaskRepository taskRepository,
    required AgentEventRepository eventRepository,
    required this._cancellation,
  }) : _tasks = taskRepository,
       _events = eventRepository;

  final AgentTaskRepository _tasks;
  final AgentEventRepository _events;
  final CancellationManager _cancellation;

  /// Whether the running task is stored as completed, after which it can no
  /// longer fail or be cancelled.
  bool isCompleted = false;

  Future<AgentRunResult> cancel(
    String taskId,
    int attempt, {
    int stepsUsed = 0,
    UnderstandingProposal? understanding,
  }) async {
    final now = DateTime.now();
    if (await _tasks.markCancelled(
      taskId,
      completedAt: now,
      onlyIfActive: true,
    )) {
      return _cancelled(taskId, attempt, now, stepsUsed);
    }
    final persisted = await _tasks.findById(taskId);
    return await _alreadyEnded(
          persisted,
          attempt,
          now: now,
          stepsUsed: stepsUsed,
          understanding: understanding,
        ) ??
        (throw StateError(
          'Failed to mark task $taskId as cancelled '
          '(status: ${persisted?.status})',
        ));
  }

  Future<AgentRunResult> complete(
    String taskId,
    int attempt,
    String answer, {
    required int stepsUsed,
    UnderstandingProposal? understanding,
  }) async {
    final now = DateTime.now();
    final didComplete = await _cancellation.raceWithCancel(
      _tasks.markCompleted(
        taskId,
        resultPayload: answer,
        completedAt: now,
        onlyIfActive: true,
      ),
    );
    if (didComplete) {
      return _completed(taskId, attempt, now, stepsUsed, answer, understanding);
    }
    final persisted = await _tasks.findById(taskId);
    final ended = await _alreadyEnded(
      persisted,
      attempt,
      now: now,
      stepsUsed: stepsUsed,
      understanding: understanding,
      answer: answer,
    );
    if (ended != null) return ended;
    _cancellation.throwIfCancelled();
    throw StateError(
      'Failed to mark task $taskId as completed '
      '(status: ${persisted?.status})',
    );
  }

  Future<AgentRunResult> fail(
    String taskId,
    int attempt,
    String errorDetails, {
    int stepsUsed = 0,
    UnderstandingProposal? understanding,
  }) async {
    final now = DateTime.now();
    if (await _tasks.markFailed(
      taskId,
      errorDetails: errorDetails,
      completedAt: now,
      onlyIfActive: true,
    )) {
      await _events.appendIfAbsent(
        taskId: taskId,
        attemptNumber: attempt,
        eventType: AgentEventType.taskFailed,
        description: errorDetails,
        status: AgentEventStatus.failed,
        completedAt: now,
      );
      return AgentRunResult(
        taskId: taskId,
        status: AgentTaskStatus.failed,
        errorDetails: errorDetails,
        stepsUsed: stepsUsed,
        understanding: understanding,
      );
    }

    final persisted = await _tasks.findById(taskId);
    if (persisted == null) {
      throw StateError(
        'Cannot fail missing task $taskId (original error: $errorDetails)',
      );
    }
    return await _alreadyEnded(
          persisted,
          attempt,
          now: now,
          stepsUsed: stepsUsed,
          understanding: understanding,
        ) ??
        AgentRunResult(
          taskId: taskId,
          status: persisted.status,
          finalAnswer: persisted.resultPayload,
          errorDetails: persisted.errorDetails ?? errorDetails,
          stepsUsed: stepsUsed,
          understanding: understanding,
        );
  }

  /// The result of a task that was completed or cancelled before this call.
  Future<AgentRunResult?> _alreadyEnded(
    AgentTask? task,
    int attempt, {
    required DateTime now,
    required int stepsUsed,
    required UnderstandingProposal? understanding,
    String? answer,
  }) async {
    if (task == null) return null;
    final endedAt = task.completedAt ?? now;
    return switch (task.status) {
      AgentTaskStatus.completed => await _completed(
        task.id,
        attempt,
        endedAt,
        stepsUsed,
        task.resultPayload ?? answer,
        understanding,
      ),
      AgentTaskStatus.cancelled => await _cancelled(
        task.id,
        attempt,
        endedAt,
        stepsUsed,
      ),
      _ => null,
    };
  }

  Future<AgentRunResult> _completed(
    String taskId,
    int attempt,
    DateTime at,
    int stepsUsed,
    String? answer,
    UnderstandingProposal? understanding,
  ) async {
    isCompleted = true;
    await _events.appendIfAbsent(
      taskId: taskId,
      attemptNumber: attempt,
      eventType: AgentEventType.taskCompleted,
      description: 'Task completed.',
      status: AgentEventStatus.success,
      completedAt: at,
    );
    return AgentRunResult(
      taskId: taskId,
      status: AgentTaskStatus.completed,
      finalAnswer: answer,
      stepsUsed: stepsUsed,
      understanding: understanding,
    );
  }

  Future<AgentRunResult> _cancelled(
    String taskId,
    int attempt,
    DateTime at,
    int stepsUsed,
  ) async {
    await _events.appendIfAbsent(
      taskId: taskId,
      attemptNumber: attempt,
      eventType: AgentEventType.taskCancelled,
      description: 'Task was cancelled.',
      status: AgentEventStatus.cancelled,
      completedAt: at,
    );
    return AgentRunResult(
      taskId: taskId,
      status: AgentTaskStatus.cancelled,
      stepsUsed: stepsUsed,
    );
  }
}
