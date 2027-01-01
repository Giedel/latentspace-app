import 'tools/tool_outcome.dart';

/// Request from the model to invoke a registered tool.
class ToolCallResponse {
  const ToolCallResponse({
    required this.toolName,
    required this.arguments,
    this.activity,
    this.isIncomplete = false,
  });

  final String toolName;
  final Map<String, Object?> arguments;

  /// The model's own name for this step, if it gave one.
  final String? activity;

  /// Whether part of what the model asked for was already left out, such as a
  /// category that does not exist.
  final bool isIncomplete;
}

/// How one call ended, as passed back to the model in the next step.
class AgentStepObservation {
  const AgentStepObservation({
    required this.toolName,
    required this.arguments,
    required this.output,
    required this.outcome,
  });

  final String toolName;
  final Map<String, Object?> arguments;
  final Map<String, Object?> output;
  final ExecutionOutcome outcome;

  bool get isError => outcome != ExecutionOutcome.succeeded;

  /// Whether the user did not allow the call, so nothing ran.
  bool get isDenied => outcome == ExecutionOutcome.permissionDenied;
}
