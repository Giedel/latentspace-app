import '../../../core/ai/agent/agent_runner_models.dart';
import '../../../core/database/app_database.dart';
import 'cancellation_report.dart';

/// High-level lifecycle phase of the current agent task session.
enum AgentSessionPhase {
  idle,
  submitting,
  running,
  awaitingPermission,
  cancelling,
  completed,
  failed,
  cancelled;

  bool get isActive =>
      this == submitting ||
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
    this.messageId,
    this.introduction = '',
    this.activity,
    this.taskId,
    this.permissionRequest,
    this.finalAnswer,
    this.errorMessage,
    this.taskStatus,
    this.goalOutcome,
    this.events = const [],
    this.toolCalls = const [],
    this.cancellationReport,
  });

  final AgentSessionPhase phase;
  final String? userRequest;

  /// The assistant message this task answers in.
  final String? messageId;

  /// What the assistant said before it started.
  final String introduction;

  /// The assistant's own name for what it is doing now.
  final String? activity;
  final String? taskId;
  final ToolPermissionRequest? permissionRequest;
  final String? finalAnswer;
  final String? errorMessage;

  /// Raw persisted `agent_tasks.status`, used for real status display.
  final String? taskStatus;

  /// The stored `agent_tasks.goal_outcome` of a task that ended.
  final String? goalOutcome;
  final List<AgentEvent> events;
  final List<AgentToolCall> toolCalls;

  /// Safe summary of the cancelled run's cleanup outcome, when one exists.
  final CancellationReport? cancellationReport;

  AgentTaskSessionState copyWith({
    AgentSessionPhase? phase,
    String? Function()? userRequest,
    String? messageId,
    String? activity,
    String? Function()? taskId,
    ToolPermissionRequest? Function()? permissionRequest,
    String? Function()? finalAnswer,
    String? Function()? errorMessage,
    String? Function()? taskStatus,
    String? Function()? goalOutcome,
    List<AgentEvent>? events,
    List<AgentToolCall>? toolCalls,
    CancellationReport? Function()? cancellationReport,
  }) {
    return AgentTaskSessionState(
      phase: phase ?? this.phase,
      userRequest: userRequest != null ? userRequest() : this.userRequest,
      messageId: messageId ?? this.messageId,
      introduction: introduction,
      activity: activity ?? this.activity,
      taskId: taskId != null ? taskId() : this.taskId,
      permissionRequest: permissionRequest != null
          ? permissionRequest()
          : this.permissionRequest,
      finalAnswer: finalAnswer != null ? finalAnswer() : this.finalAnswer,
      errorMessage: errorMessage != null ? errorMessage() : this.errorMessage,
      taskStatus: taskStatus != null ? taskStatus() : this.taskStatus,
      goalOutcome: goalOutcome != null ? goalOutcome() : this.goalOutcome,
      events: events ?? this.events,
      toolCalls: toolCalls ?? this.toolCalls,
      cancellationReport: cancellationReport != null
          ? cancellationReport()
          : this.cancellationReport,
    );
  }
}
