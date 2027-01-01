import '../reversal/reversal_service.dart';

/// Outcome category of one cancelled-interaction cleanup attempt.
enum CancellationCleanupStatus {
  /// The cancelled interaction history was removed.
  cleaned,

  /// The task no longer exists; there was nothing left to remove.
  alreadyCleaned,

  /// The task exists but is not cancelled, so nothing was changed.
  notCancelled,

  /// Journal entries or snapshots still require recovery; everything was kept.
  preservedForRecovery,

  /// A linked message could not be proven to belong to this task.
  ownershipRejected,

  /// Task-owned snapshot files could not be fully discarded.
  snapshotCleanupFailed,

  /// The final database transaction failed and was rolled back.
  databaseCleanupFailed,
}

/// Honest outcome of cleaning one cancelled Agent Task.
///
/// Counts describe only work this call actually performed. A cleanup that
/// preserved the interaction reports what it kept instead of claiming success.
class CancellationCleanupResult {
  const CancellationCleanupResult({
    required this.taskId,
    required this.status,
    this.reversal = const ReversalSummary(),
    this.removedMessages = 0,
    this.discardedSnapshotFiles = 0,
    this.removedSnapshotRows = 0,
    this.preservedSnapshotRows = 0,
    this.preservedJournalEntries = 0,
    this.keptChanges = const [],
    this.unclearChanges = const [],
    this.detail,
  }) : assert(removedMessages >= 0 && removedMessages <= 2),
       assert(discardedSnapshotFiles >= 0),
       assert(removedSnapshotRows >= 0),
       assert(preservedSnapshotRows >= 0),
       assert(preservedJournalEntries >= 0);

  final String taskId;
  final CancellationCleanupStatus status;

  /// Verified outcome of the reversal pass (zero when it did not run).
  final ReversalSummary reversal;

  /// Conversation messages permanently removed (0..2).
  final int removedMessages;

  /// Snapshot storage files verified removed by this call.
  final int discardedSnapshotFiles;

  /// Snapshot rows removed by this call.
  final int removedSnapshotRows;

  /// Snapshot rows deliberately left in place.
  final int preservedSnapshotRows;

  /// Journal entries deliberately left for recovery.
  final int preservedJournalEntries;

  /// Tool names of completed changes that cannot be undone, in call order.
  final List<String> keptChanges;

  /// Tool names of changes that reported an error and may have been made.
  final List<String> unclearChanges;

  /// Fixed, content-free code explaining a non-success status.
  final String? detail;

  bool get historyRemoved =>
      status == CancellationCleanupStatus.cleaned ||
      status == CancellationCleanupStatus.alreadyCleaned;

  @override
  String toString() =>
      'CancellationCleanupResult(task: $taskId, status: ${status.name}, '
      'reversal: ${reversal.reversed} reversed / ${reversal.skipped} skipped / '
      '${reversal.failed} failed / ${reversal.unresolved} unresolved, '
      'messages: $removedMessages removed, '
      'snapshot files: $discardedSnapshotFiles discarded, '
      'snapshot rows: $removedSnapshotRows removed / '
      '$preservedSnapshotRows preserved, '
      'journal entries preserved: $preservedJournalEntries'
      '${detail == null ? '' : ', detail: $detail'})';
}
