/// What the model decided to do next.
sealed class AgentModelResponse {
  const AgentModelResponse();
}

/// Request from the model to invoke a registered tool.
class ToolCallResponse extends AgentModelResponse {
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

/// Final user-facing answer completing the task.
class FinalAnswerResponse extends AgentModelResponse {
  const FinalAnswerResponse({required this.answer});

  final String answer;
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
}
