import '../database/app_database.dart' show DomainActionJournalEntry;

/// Outcome of one reversal attempt for one journal entry.
enum ReversalOutcome { reversed, skipped, failed }

/// Safe result of attempting to reverse one journal entry.
///
/// It carries only a fixed machine-readable [reasonCode] and a capped,
/// user-safe [safeMessage] - never raw exception text or domain content.
class ReversalResult {
  const ReversalResult.reversed()
    : outcome = ReversalOutcome.reversed,
      reasonCode = null,
      safeMessage = null;

  const ReversalResult.skipped({
    required this.reasonCode,
    required this.safeMessage,
  }) : outcome = ReversalOutcome.skipped;

  const ReversalResult.failed({
    required this.reasonCode,
    required this.safeMessage,
  }) : outcome = ReversalOutcome.failed;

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
