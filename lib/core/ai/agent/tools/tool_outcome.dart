import 'tool_exceptions.dart';

/// Stable, machine-readable categories for tool failures.
///
/// Codes describe a category of outcome, never a specific tool or exception
/// text. New codes are added only for genuinely new categories.
abstract final class ToolErrorCode {
  static const unknownTool = 'unknown_tool';
  static const invalidArguments = 'invalid_arguments';
  static const permissionDenied = 'permission_denied';
  static const executionFailed = 'execution_failed';

  static const all = <String>{
    unknownTool,
    invalidArguments,
    permissionDenied,
    executionFailed,
  };
}

/// Internal-only details about a tool failure.
///
/// [message] and [stackTrace] are for logging and debugging. Only a capped
/// [exceptionType] may be persisted as audit metadata; the rest must never be
/// written to the database or sent to the model or the user.
class ToolDiagnostic {
  const ToolDiagnostic({
    required this.exceptionType,
    required this.message,
    this.stackTrace,
  });

  /// Maximum length of the exception type persisted in audit metadata.
  static const maxAuditTypeLength = 120;

  final String exceptionType;
  final String message;
  final StackTrace? stackTrace;

  /// Sanitized, capped type name safe for structured audit JSON.
  String get auditType => _cap(exceptionType, maxAuditTypeLength);
}

/// The result of one completed tool attempt.
///
/// It separates three channels: the model-facing observation
/// ([modelMessage]/[errorCode]), the user-facing [userMessage], and the
/// internal [diagnostic]. It never represents task control signals such as
/// cancellation or a failed permission request.
class ToolExecutionOutcome {
  const ToolExecutionOutcome.success(this.data)
    : errorCode = null,
      modelMessage = null,
      userMessage = null,
      modelDetail = null,
      diagnostic = null;

  const ToolExecutionOutcome.failure({
    required String errorCode,
    required String modelMessage,
    required String userMessage,
    String? modelDetail,
    ToolDiagnostic? diagnostic,
    Map<String, Object?> data = const {},
  }) : this._failure(
         errorCode: errorCode,
         modelMessage: modelMessage,
         userMessage: userMessage,
         modelDetail: modelDetail,
         diagnostic: diagnostic,
         data: data,
       );

  const ToolExecutionOutcome._failure({
    required this.errorCode,
    required this.modelMessage,
    required this.userMessage,
    this.modelDetail,
    this.diagnostic,
    this.data = const {},
  });

  final Map<String, Object?> data;
  final String? errorCode;
  final String? modelMessage;
  final String? userMessage;

  /// What was wrong with the arguments, so the model can correct them. Never
  /// shown to the user or written to the audit.
  final String? modelDetail;
  final ToolDiagnostic? diagnostic;

  bool get isError => errorCode != null;

  /// Safe observation passed back to the model.
  ///
  /// Success keeps today's flat data shape. Failure keeps the existing
  /// `error` string and adds the stable `error_code`, with `details` when the
  /// arguments were rejected.
  Map<String, Object?> toModelObservation() => isError
      ? {
          'error': modelMessage,
          'error_code': errorCode,
          'details': ?modelDetail,
        }
      : data;

  /// Structured audit payload.
  ///
  /// Success returns the original flat data. Failure contains only the
  /// status, stable code, safe model message, and capped exception type.
  /// Raw exception messages and stack traces are deliberately excluded.
  Map<String, Object?> toAuditJson() {
    if (!isError) {
      return data;
    }
    final diagnostic = this.diagnostic;
    return {
      'status': 'error',
      'error_code': errorCode,
      'message': modelMessage,
      if (diagnostic != null) 'diagnostic': {'type': diagnostic.auditType},
    };
  }
}

/// Removes control characters and caps [value] to [maxLength] characters.
String _cap(String value, int maxLength) {
  final normalized = value
      .replaceAll(RegExp(r'[\u0000-\u001F\u007F]'), ' ')
      .trim();
  if (normalized.length <= maxLength) {
    return normalized;
  }
  return '${normalized.substring(0, maxLength - 3)}...';
}

/// Longest explanation of rejected arguments given to the model.
const _maxModelDetailLength = 300;

/// Longest tool name quoted in a model-facing message.
const _maxToolNameLength = 64;

/// Keeps only letters, numbers, underscores, hyphens, and periods.
///
/// Runs of other characters (quotes, backslashes, whitespace, control
/// characters, punctuation) become one underscore so a hostile name cannot
/// break out of a quoted identifier or inject instructions. The result is
/// capped at 64 characters.
String sanitizeToolNameForMessage(String value) {
  final sanitized = value
      .replaceAll(RegExp(r'[^A-Za-z0-9_.-]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  if (sanitized.isEmpty) {
    return 'unknown';
  }
  return _cap(sanitized, _maxToolNameLength);
}

/// Maps a thrown error to a structured, safe tool outcome.
///
/// The original exception text is kept only in [ToolExecutionOutcome.diagnostic]
/// for internal logging. Model and user messages are fixed per category and
/// never interpolate the exception message. The one exception is a rejected
/// argument: its message names only the argument and the rule it broke, so the
/// model gets it as [ToolExecutionOutcome.modelDetail].
ToolExecutionOutcome toolOutcomeFromException(
  Object error, {
  required String toolName,
  StackTrace? stackTrace,
}) {
  final safeName = sanitizeToolNameForMessage(toolName);
  final diagnostic = ToolDiagnostic(
    exceptionType: error.runtimeType.toString(),
    message: error is ToolException ? error.message : error.toString(),
    stackTrace: stackTrace,
  );

  if (error is UnknownToolException) {
    return ToolExecutionOutcome.failure(
      errorCode: ToolErrorCode.unknownTool,
      modelMessage:
          'Unknown tool: "$safeName". Use one of the tools listed in the prompt.',
      userMessage: 'The assistant tried to use an unavailable tool.',
      diagnostic: diagnostic,
    );
  }
  if (error is ToolValidationException) {
    return ToolExecutionOutcome.failure(
      errorCode: ToolErrorCode.invalidArguments,
      modelMessage:
          'Invalid arguments for "$safeName". Check the tool schema and retry.',
      userMessage: '"$safeName" could not run because its input was invalid.',
      modelDetail: _cap(error.message, _maxModelDetailLength),
      diagnostic: diagnostic,
    );
  }
  if (error is ToolPermissionException) {
    return ToolExecutionOutcome.failure(
      errorCode: ToolErrorCode.permissionDenied,
      modelMessage: 'Permission denied for "$safeName".',
      userMessage: 'Permission was denied for "$safeName".',
      diagnostic: diagnostic,
    );
  }
  return ToolExecutionOutcome.failure(
    errorCode: ToolErrorCode.executionFailed,
    modelMessage: 'Tool "$safeName" failed.',
    userMessage: '"$safeName" could not complete.',
    diagnostic: diagnostic,
  );
}
