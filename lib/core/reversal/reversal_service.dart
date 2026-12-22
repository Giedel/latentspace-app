/// Aggregated outcome of one task's reversal pass.
///
/// [unresolved] counts entries left in the journal because completion could
/// not be proven; they are never retried automatically.
class ReversalSummary {
  const ReversalSummary({
    this.reversed = 0,
    this.skipped = 0,
    this.failed = 0,
    this.unresolved = 0,
  }) : assert(reversed >= 0),
       assert(skipped >= 0),
       assert(failed >= 0),
       assert(unresolved >= 0);

  final int reversed;
  final int skipped;
  final int failed;
  final int unresolved;

  /// Whether any completed action was not successfully reversed.
  bool get hasKeptActions => skipped + failed + unresolved > 0;
}

/// Orchestrates reversal of a cancelled task's journaled actions.
///
/// This is a contract only. The later implementation owns these rules:
///
/// 1. Process a task's journal entries newest-first.
/// 2. Resolve a domain handler for each entry. An action without a handler is
///    resolved as skipped or failed with a durable report; it is never
///    silently dropped.
/// 3. Check the live state against the entry's expected state before acting.
///    A mismatch is skipped, never an overwrite of newer user changes.
/// 4. Journal resolution:
///    - Reversed entries are verified and resolved before they are deleted.
///    - Failed or skipped entries are first saved as durable failure reports,
///      then their resolved journal entries may be deleted.
///    - Pending entries remain until action completion can be proven.
///    - Reversing entries remain until reversal completion can be proven.
///    - Unresolved entries are never deleted.
/// 5. Never automatically retry a pending or reversing entry, and never
///    repeat a reversal without checking current state and task ownership.
///    Crash recovery of unresolved cases belongs to a later task.
/// 6. Run before cancelled-task deletion, because journal rows restrict it.
/// 7. Return a bounded summary for honest user-facing reporting.
///
/// It does not delete conversations, tasks, tool-call audit rows, or events;
/// cancelled-interaction cleanup is a separate responsibility.
abstract interface class ReversalService {
  Future<ReversalSummary> reverseTaskActions({
    required String taskId,
    String? conversationId,
  });
}

/// Explicit, user-initiated recovery of a task's preserved journal entries.
///
/// Recovery is never automatic: a person asks for it. It retries only entries
/// that a previous attempt left `failed` or `reversing`; `pending` entries
/// belong to the cleanup path and are not touched.
abstract interface class TaskRecoveryService {
  Future<ReversalSummary> recoverTaskActions({
    required String taskId,
    String? conversationId,
  });
}
