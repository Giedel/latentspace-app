/// Base type for errors raised by the tool layer.
class ToolException implements Exception {
  const ToolException(this.message);

  final String message;

  @override
  String toString() => '$runtimeType: $message';
}

class UnknownToolException extends ToolException {
  const UnknownToolException(String toolName)
    : super('Unknown tool: $toolName');
}

class ToolValidationException extends ToolException {
  const ToolValidationException(super.message, {this.arguments = const {}});

  /// The arguments that are wrong, when [message] does not name them.
  final Set<String> arguments;
}

class ToolPermissionException extends ToolException {
  const ToolPermissionException(super.message);
}

class ToolExecutionException extends ToolException {
  const ToolExecutionException(super.message);
}

/// A failure that may go away by itself, such as a lost connection.
class ToolTemporaryException extends ToolExecutionException {
  const ToolTemporaryException(super.message);
}

/// Thrown by a tool that observed cooperative cancellation.
///
/// It is a [ToolException] so existing tool error handling can recognize it.
/// Dedicated cancellation handling will be added to AgentRunner in T2.
class ToolCancelledException extends ToolException {
  const ToolCancelledException([
    super.message = 'Tool execution was cancelled',
  ]);
}
