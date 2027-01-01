import 'dart:convert';

import 'tool_exceptions.dart';

/// What happened to one call of the model. Calls that ran and calls that were
/// refused use the same values.
enum ExecutionOutcome {
  /// The tool returned a result, or a check after an error found the change.
  succeeded('succeeded'),

  /// Refused before running.
  invalidArguments('invalid_arguments'),

  /// No item, or several, fit the name.
  unclearTarget('unclear_target'),

  /// Unknown, not open, or not usable now.
  unavailable('unavailable'),

  /// The user or the policy said no.
  permissionDenied('permission_denied'),

  /// Skipped, because of something that happened before it.
  notRun('not_run'),

  /// Repeats a call that already succeeded.
  alreadyDone('already_done'),

  /// It ran and provably changed nothing.
  executionFailed('execution_failed'),

  /// The same, and trying again may help.
  temporaryFailure('temporary_failure'),

  /// It failed, and data may have changed.
  outcomeUnknown('outcome_unknown'),

  /// The user pressed Stop.
  cancelled('cancelled');

  const ExecutionOutcome(this.wire);

  /// The stored value.
  final String wire;

  static ExecutionOutcome? fromWire(Object? wire) =>
      values.where((value) => value.wire == wire).firstOrNull;
}

/// What supports a change that succeeded.
enum Confirmation {
  /// The stored record was read, and everything the call asked for is there.
  confirmed,

  /// The record was read, and part of the request is missing.
  incomplete,

  /// Nothing was compared, or the stored data does not show the change.
  unconfirmed,
}

/// The outcome in [resultJson], the stored result of a call. Null for a call
/// from before outcomes were stored, or one that never finished.
({ExecutionOutcome outcome, Confirmation? confirmation})? outcomeOf(
  String? resultJson,
) {
  final execution = executionIn(resultJson);
  final outcome = ExecutionOutcome.fromWire(execution['outcome']);
  return outcome == null
      ? null
      : (
          outcome: outcome,
          confirmation: Confirmation.values
              .asNameMap()[execution['confirmation']],
        );
}

/// What [resultJson] says about the call itself, empty if it says nothing.
Map<String, Object?> executionIn(String? resultJson) {
  if (resultJson == null) return const {};
  try {
    return switch (jsonDecode(resultJson)) {
      {SettledCall.auditKey: final Map<String, Object?> execution} => execution,
      _ => const {},
    };
  } on FormatException {
    // Damaged data proves nothing.
    return const {};
  }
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

/// How one call ended.
///
/// It separates three channels: what the model is told ([toModelObservation]),
/// the user-facing [userMessage], and the internal [diagnostic]. It never
/// represents a failed permission request.
class SettledCall {
  /// [confirmation] is null for a call that changes nothing.
  const SettledCall.success(this.data, {this.confirmation})
    : outcome = ExecutionOutcome.succeeded,
      modelMessage = null,
      userMessage = null,
      modelDetail = null,
      rejected = const {},
      offered = const {},
      diagnostic = null;

  const SettledCall.failure({
    required this.outcome,
    required String this.modelMessage,
    required String this.userMessage,
    this.modelDetail,
    this.rejected = const {},
    this.offered = const {},
    this.diagnostic,
  }) : assert(outcome != ExecutionOutcome.succeeded),
       data = const {},
       confirmation = null;

  /// Holds the outcome inside the stored result of a call. Results from before
  /// outcomes were stored do not have it.
  static const auditKey = 'execution';

  /// Inside it: what the model wrote when the tool got something else, the
  /// arguments that were wrong, and the items the model could choose from.
  static const askedKey = 'asked';
  static const rejectedKey = 'rejected';
  static const offeredKey = 'offered';

  final ExecutionOutcome outcome;
  final Confirmation? confirmation;
  final Map<String, Object?> data;
  final String? modelMessage;
  final String? userMessage;

  /// What was wrong with the arguments, so the model can correct them. Never
  /// shown to the user or written to the audit.
  final String? modelDetail;

  /// The arguments that were wrong.
  final Set<String> rejected;

  /// The ids of the items the model could choose from.
  final Set<String> offered;
  final ToolDiagnostic? diagnostic;

  bool get isError => outcome != ExecutionOutcome.succeeded;

  /// What the model is told: the data of a success, or the reason of a failure.
  Map<String, Object?> toModelObservation() => isError
      ? {
          'error': modelMessage,
          'error_code': outcome.wire,
          'details': ?modelDetail,
        }
      : data;

  /// The stored result: the data of a success, or the safe facts of a failure,
  /// and the outcome in both.
  ///
  /// Raw exception messages and stack traces are deliberately left out.
  Map<String, Object?> toAuditJson({
    Map<String, Object?>? asked,
    Set<String> rejected = const {},
  }) {
    final diagnostic = this.diagnostic;
    return {
      if (isError) ...{
        'status': 'error',
        'error_code': outcome.wire,
        'message': modelMessage,
        if (diagnostic != null) 'diagnostic': {'type': diagnostic.auditType},
      } else
        ...data,
      auditKey: {
        'outcome': outcome.wire,
        'confirmation': ?confirmation?.name,
        askedKey: ?asked,
        if (rejected.isNotEmpty) rejectedKey: [...rejected],
        if (offered.isNotEmpty) offeredKey: [...offered],
      },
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

/// Maps a thrown error to how the call ended, when nothing was changed.
///
/// The original exception text is kept only in [SettledCall.diagnostic]
/// for internal logging. Model and user messages are fixed per category and
/// never interpolate the exception message. The one exception is a rejected
/// argument: its message names only the argument and the rule it broke, so the
/// model gets it as [SettledCall.modelDetail].
SettledCall toolOutcomeFromException(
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
    return SettledCall.failure(
      outcome: ExecutionOutcome.unavailable,
      modelMessage:
          'Unknown tool: "$safeName". Use one of the tools listed in the prompt.',
      userMessage: 'The assistant tried to use an unavailable tool.',
      diagnostic: diagnostic,
    );
  }
  if (error is ToolValidationException) {
    return SettledCall.failure(
      outcome: ExecutionOutcome.invalidArguments,
      modelMessage:
          'Invalid arguments for "$safeName". Check the tool schema and retry.',
      userMessage: '"$safeName" could not run because its input was invalid.',
      modelDetail: _cap(error.message, _maxModelDetailLength),
      rejected: error.arguments,
      diagnostic: diagnostic,
    );
  }
  if (error is ToolPermissionException) {
    return SettledCall.failure(
      outcome: ExecutionOutcome.permissionDenied,
      modelMessage: 'Permission denied for "$safeName".',
      userMessage: 'Permission was denied for "$safeName".',
      diagnostic: diagnostic,
    );
  }
  if (error is ToolTemporaryException) {
    return SettledCall.failure(
      outcome: ExecutionOutcome.temporaryFailure,
      modelMessage: 'Tool "$safeName" failed for now. It may work once more.',
      userMessage: '"$safeName" could not complete for now.',
      diagnostic: diagnostic,
    );
  }
  return SettledCall.failure(
    outcome: ExecutionOutcome.executionFailed,
    modelMessage: 'Tool "$safeName" failed.',
    userMessage: '"$safeName" could not complete.',
    diagnostic: diagnostic,
  );
}

/// How a changing call ended that reported [error] when nobody can tell whether
/// it changed something.
SettledCall unknownOutcome(
  Object error, {
  required String toolName,
  StackTrace? stackTrace,
}) {
  final safeName = sanitizeToolNameForMessage(toolName);
  return SettledCall.failure(
    outcome: ExecutionOutcome.outcomeUnknown,
    modelMessage:
        '"$safeName" reported an error, and it is not known whether something '
        'was changed. Tell the user this. Do not try it again.',
    userMessage:
        '"$safeName" reported an error. It is not known whether something was '
        'changed.',
    diagnostic: ToolDiagnostic(
      exceptionType: error.runtimeType.toString(),
      message: error is ToolException ? error.message : error.toString(),
      stackTrace: stackTrace,
    ),
  );
}
