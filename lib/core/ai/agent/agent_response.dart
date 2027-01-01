import 'tools/tool_outcome.dart';

/// Request from the model to invoke a registered tool.
class ToolCallResponse {
  const ToolCallResponse({
    required this.toolName,
    required this.arguments,
    this.activity,
  });

  final String toolName;
  final Map<String, Object?> arguments;

  /// The model's own name for this step, if it gave one.
  final String? activity;
}

/// Record of one completed or failed tool invocation passed back to the model
/// in subsequent steps.
class AgentStepObservation {
  const AgentStepObservation({
    required this.toolName,
    required this.arguments,
    required this.output,
    required this.isError,
  });

  final String toolName;
  final Map<String, Object?> arguments;
  final Map<String, Object?> output;
  final bool isError;

  /// Whether the user did not allow the call, so nothing ran.
  bool get isDenied => output['error_code'] == ToolErrorCode.permissionDenied;
}
