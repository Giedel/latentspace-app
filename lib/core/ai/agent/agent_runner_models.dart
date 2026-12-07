import 'agent_response.dart';

/// Decision returned by the user after reviewing the model's understanding.
enum UnderstandingAction { approve, correct, cancel }

class UnderstandingDecision {
  const UnderstandingDecision._({
    required this.action,
    this.correction,
    this.grantedTools,
  });

  const UnderstandingDecision.approve({List<String>? grantedTools})
      : this._(action: UnderstandingAction.approve, grantedTools: grantedTools);

  const UnderstandingDecision.cancel()
      : this._(action: UnderstandingAction.cancel);

  factory UnderstandingDecision.correct(String correction) {
    final trimmed = correction.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(
        correction,
        'correction',
        'Correction text must not be empty',
      );
    }
    return UnderstandingDecision._(
      action: UnderstandingAction.correct,
      correction: trimmed,
    );
  }

  final UnderstandingAction action;
  final String? correction;

  /// Explicit tool allowlist granted by the user when approving understanding.
  /// When null or empty, no destructive tools receive scope approval.
  /// Any tool not proposed in `UnderstandingProposal.allowedTools` is excluded.
  final List<String>? grantedTools;
}

/// User decision for an explicit tool permission prompt.
enum ToolPermissionGrant {
  /// Approve only this tool invocation.
  allowOnce,

  /// Approve this tool for the remainder of the current task (applies to
  /// destructive tools; sensitive and external tools still require per-call
  /// confirmation).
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
  });

  final String taskId;
  final String toolCallId;
  final String toolName;
  final String risk;
  final Map<String, Object?> arguments;
  final String reason;
}

/// Result returned by `AgentRunner.runTask`.
class AgentRunResult {
  const AgentRunResult({
    required this.taskId,
    required this.status,
    this.finalAnswer,
    this.errorDetails,
    this.stepsUsed = 0,
    this.understanding,
  });

  final String taskId;
  final String status;
  final String? finalAnswer;
  final String? errorDetails;
  final int stepsUsed;
  final UnderstandingProposal? understanding;
}

/// Thrown when starting a task while another task is already active.
class AgentRunnerBusyException implements Exception {
  const AgentRunnerBusyException(this.message);

  final String message;

  @override
  String toString() => 'AgentRunnerBusyException: $message';
}

typedef UnderstandingConfirmationHandler = Future<UnderstandingDecision>
    Function(UnderstandingProposal proposal);

typedef ToolPermissionHandler = Future<bool> Function(
  ToolPermissionRequest request,
);

typedef ToolPermissionDecisionHandler = Future<ToolPermissionGrant> Function(
  ToolPermissionRequest request,
);
