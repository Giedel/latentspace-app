import 'agent_tool.dart';

/// How the stored data compares with what a call asked for.
enum ChangeState {
  /// Everything the call asked for is there.
  asRequested,

  /// The record is there, but part of the request is missing, such as an alert
  /// that cannot sound.
  partly,

  /// The stored data does not show the change.
  other;

  static ChangeState of({required bool isAsRequested}) =>
      isAsRequested ? asRequested : other;
}

/// A changing tool that can look up what its call did to the stored data.
///
/// The engine uses it twice: after a success, to confirm it, and after an error,
/// to find out whether something was saved anyway. A tool without it is never
/// confirmed, and its errors leave an unknown outcome.
abstract interface class ChecksChange {
  /// What is stored now of everything a call with [arguments] affects, or null
  /// when there is nothing. It only reads, and equal data gives equal values.
  ///
  /// A new record is found by the id of its call, `ToolContext.toolCallId`.
  Future<Object?> stored(ToolContext context, Map<String, Object?> arguments);

  /// Compares [before] and [after], two results of [stored], with [arguments].
  ///
  /// [result] is null when the call ended with an error.
  ChangeState compare(
    Map<String, Object?> arguments, {
    required Object? before,
    required Object? after,
    required ToolResult? result,
  });
}

/// The state of a deleted record. [before] and [after] are the record while it
/// is active, so a record that was not there cannot count as deleted.
ChangeState deletedState(Object? before, Object? after) =>
    ChangeState.of(isAsRequested: before != null && after == null);

/// Whether [stored] has the value the call asked for. Null asks for nothing.
bool hasValue(Object? requested, Object? stored) =>
    requested == null || requested == stored;

/// The same for text that is stored without the spaces around it.
bool hasText(String? requested, String? stored) =>
    requested == null || requested.trim() == stored;

/// The same for text where blank clears the field.
bool hasOptionalText(String? requested, String? stored) =>
    requested == null ||
    requested == stored ||
    requested.trim().isEmpty && stored == null;

/// The same for a moment, which is stored in milliseconds.
bool hasMoment(DateTime? requested, DateTime? stored) =>
    requested == null ||
    requested.millisecondsSinceEpoch == stored?.millisecondsSinceEpoch;
