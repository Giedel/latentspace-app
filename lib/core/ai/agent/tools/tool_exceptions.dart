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
  const ToolValidationException(super.message);
}

class ToolPermissionException extends ToolException {
  const ToolPermissionException(super.message);
}

class ToolExecutionException extends ToolException {
  const ToolExecutionException(super.message);
}
