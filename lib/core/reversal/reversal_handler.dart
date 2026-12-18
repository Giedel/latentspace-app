import '../database/app_database.dart' show DomainActionJournalEntry;

/// Outcome of one reversal attempt for one journal entry.
enum ReversalOutcome { reversed, skipped, failed }

/// Safe result of attempting to reverse one journal entry.
///
/// It carries only a fixed machine-readable [reasonCode] and a capped,
/// user-safe [safeMessage] - never raw exception text or domain content.
class ReversalResult {
  /// Maximum length of [reasonCode] persisted in a failure report.
  static const int maxReasonCodeLength = 64;

  /// Maximum length of [safeMessage]; matches the failure report column.
  static const int maxSafeMessageLength = 200;

  /// Fixed reason used when a handler supplies none.
  static const String fallbackReasonCode = 'reversal_unavailable';

  /// Fixed message used when a handler supplies none.
  static const String fallbackSafeMessage =
      'The action could not be reversed safely.';

  /// Returns a non-empty reason code within [maxReasonCodeLength].
  static String sanitizeReasonCode(String? raw) {
    final value = (raw ?? '').trim();
    if (value.isEmpty) return fallbackReasonCode;
    return value.length <= maxReasonCodeLength
        ? value
        : value.substring(0, maxReasonCodeLength);
  }

  /// Returns a non-empty message within [maxSafeMessageLength].
  static String sanitizeSafeMessage(String? raw) {
    final value = (raw ?? '').trim();
    if (value.isEmpty) return fallbackSafeMessage;
    return value.length <= maxSafeMessageLength
        ? value
        : value.substring(0, maxSafeMessageLength);
  }

  const ReversalResult.reversed()
    : outcome = ReversalOutcome.reversed,
      reasonCode = null,
      safeMessage = null;

  const ReversalResult.skipped({
    required this.reasonCode,
    required this.safeMessage,
  }) : assert(
         (reasonCode ?? '').length > 0 &&
             (reasonCode ?? '').length <= maxReasonCodeLength,
       ),
       assert(
         (safeMessage ?? '').length > 0 &&
             (safeMessage ?? '').length <= maxSafeMessageLength,
       ),
       outcome = ReversalOutcome.skipped;

  const ReversalResult.failed({
    required this.reasonCode,
    required this.safeMessage,
  }) : assert(
         (reasonCode ?? '').length > 0 &&
             (reasonCode ?? '').length <= maxReasonCodeLength,
       ),
       assert(
         (safeMessage ?? '').length > 0 &&
             (safeMessage ?? '').length <= maxSafeMessageLength,
       ),
       outcome = ReversalOutcome.failed;

  final ReversalOutcome outcome;
  final String? reasonCode;
  final String? safeMessage;
}

/// Domain-owned reversal of actions recorded in the domain action journal.
///
/// A handler knows how to undo one domain's journaled actions, for example
/// Notes. It must:
/// - compare the live domain state with the entry's expected state and never
///   overwrite newer user changes;
/// - verify the reversal before reporting success;
/// - return [ReversalResult.skipped] or [ReversalResult.failed] instead of
///   throwing for expected domain conflicts.
abstract interface class ReversalHandler {
  /// Journal domain this handler owns, for example `notes`.
  String get domain;

  /// Whether this handler understands [entry]'s action.
  bool supports(DomainActionJournalEntry entry);

  /// Reverses one journal entry and verifies the result.
  Future<ReversalResult> reverse(DomainActionJournalEntry entry);
}
