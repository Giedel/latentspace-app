import '../../../core/ai/agent/agent_response.dart';
import '../../../core/ai/agent/agent_runner_models.dart';
import '../../../core/database/app_database.dart';

/// High-level lifecycle phase of the current agent task session.
enum AgentSessionPhase {
  idle,
  submitting,
  awaitingUnderstanding,
  running,
  awaitingPermission,
  cancelling,
  completed,
  failed,
  cancelled;

  bool get isActive =>
      this == submitting ||
      this == awaitingUnderstanding ||
      this == running ||
      this == awaitingPermission ||
      this == cancelling;
}

/// Immutable state for the agent task session shown by the C3 approval UI.
///
/// It only holds persisted, user-facing data. Token streams and model reasoning
/// are never stored here.
class AgentTaskSessionState {
  const AgentTaskSessionState({
    this.phase = AgentSessionPhase.idle,
    this.userRequest,
    this.taskId,
    this.proposal,
    this.selectedTools = const {},
    this.permissionRequest,
    this.finalAnswer,
    this.errorMessage,
    this.taskStatus,
    this.events = const [],
    this.toolCalls = const [],
  });

  final AgentSessionPhase phase;
  final String? userRequest;
  final String? taskId;
  final UnderstandingProposal? proposal;

  /// Tools the user explicitly selected to grant when approving understanding.
  /// Empty means no destructive-task scope was granted.
  final Set<String> selectedTools;
  final ToolPermissionRequest? permissionRequest;
  final String? finalAnswer;
  final String? errorMessage;

  /// Raw persisted `agent_tasks.status`, used for real status display.
  final String? taskStatus;
  final List<AgentEvent> events;
  final List<AgentToolCall> toolCalls;

  AgentTaskSessionState copyWith({
    AgentSessionPhase? phase,
    String? Function()? userRequest,
    String? Function()? taskId,
    UnderstandingProposal? Function()? proposal,
    Set<String>? selectedTools,
    ToolPermissionRequest? Function()? permissionRequest,
    String? Function()? finalAnswer,
    String? Function()? errorMessage,
    String? Function()? taskStatus,
    List<AgentEvent>? events,
    List<AgentToolCall>? toolCalls,
  }) {
    return AgentTaskSessionState(
      phase: phase ?? this.phase,
      userRequest: userRequest != null ? userRequest() : this.userRequest,
      taskId: taskId != null ? taskId() : this.taskId,
      proposal: proposal != null ? proposal() : this.proposal,
      selectedTools: selectedTools ?? this.selectedTools,
      permissionRequest: permissionRequest != null
          ? permissionRequest()
          : this.permissionRequest,
      finalAnswer: finalAnswer != null ? finalAnswer() : this.finalAnswer,
      errorMessage: errorMessage != null ? errorMessage() : this.errorMessage,
      taskStatus: taskStatus != null ? taskStatus() : this.taskStatus,
      events: events ?? this.events,
      toolCalls: toolCalls ?? this.toolCalls,
    );
  }
}
