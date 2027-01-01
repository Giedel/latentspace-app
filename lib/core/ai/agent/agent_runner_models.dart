import '../../cancellation/cancellation_cleanup_result.dart';
import 'agent_status.dart';

/// User decision for an explicit tool permission prompt.
enum ToolPermissionGrant {
  /// Approve only this tool invocation.
  allowOnce,

  /// Approve internet access for the remainder of the current task. Every
  /// other tool still requires per-call confirmation.
  allowForTask,

  /// Deny this tool invocation.
  deny,
}

/// Request presented to the user when a tool call requires explicit approval.
class ToolPermissionRequest {
  const ToolPermissionRequest({
    required this.taskId,
    required this.toolCallId,
    required this.toolName,
    required this.risk,
    required this.arguments,
    required this.reason,
    this.target,
  });

  final String taskId;
  final String toolCallId;
  final String toolName;
  final String risk;
  final Map<String, Object?> arguments;
  final String reason;

  /// Name of the item the call affects, when the tool can tell.
  final String? target;
}

/// Result returned by `AgentRunner.runTask`.
class AgentRunResult {
  const AgentRunResult({
    required this.taskId,
    required this.status,
    this.goalOutcome,
    this.finalAnswer,
    this.errorDetails,
    this.stepsUsed = 0,
    this.cancellationCleanup,
  });

  final String taskId;
  final String status;

  /// The stored goal outcome. Null without a task, and for a cancelled one.
  final GoalOutcome? goalOutcome;
  final String? finalAnswer;
  final String? errorDetails;

  /// Model turns of the whole request, or 0 when no task was started.
  final int stepsUsed;

  /// Honest outcome of cancelled-interaction cleanup, when it was attempted.
  ///
  /// Null means no cleanup result exists; it never implies cleanup succeeded.
  final CancellationCleanupResult? cancellationCleanup;

  /// Returns this result with [cleanup] attached, preserving every field.
  AgentRunResult withCancellationCleanup(CancellationCleanupResult cleanup) {
    return AgentRunResult(
      taskId: taskId,
      status: status,
      goalOutcome: goalOutcome,
      finalAnswer: finalAnswer,
      errorDetails: errorDetails,
      stepsUsed: stepsUsed,
      cancellationCleanup: cleanup,
    );
  }
}

/// Thrown when starting a task while another task is already active.
class AgentRunnerBusyException implements Exception {
  const AgentRunnerBusyException(this.message);

  final String message;

  @override
  String toString() => 'AgentRunnerBusyException: $message';
}

typedef ToolPermissionHandler = Future<bool> Function(
  ToolPermissionRequest request,
);

typedef ToolPermissionDecisionHandler = Future<ToolPermissionGrant> Function(
  ToolPermissionRequest request,
);
