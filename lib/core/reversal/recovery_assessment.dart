import '../ai/agent/agent_status.dart';

/// Recovery state derived only from journal entry statuses.
///
/// Priority is fixed: any failed entry is [blocked], otherwise any reversing
/// entry is [interrupted], otherwise any pending entry is [pending], otherwise
/// [complete]. Skipped entries are resolved and never make a state pending.
enum RecoveryState { pending, interrupted, blocked, complete }

/// Immutable, read-only recovery summary for one task.
///
/// It contains only counts and already-approved safe messages. It never holds
/// database rows, target ids, reason codes, or paths.
class TaskRecoveryAssessment {
  TaskRecoveryAssessment({
    required this.taskId,
    required this.taskStatus,
    required Map<String, int> entryCounts,
    required List<String> safeMessages,
    required this.unrestoredSnapshotRows,
    required this.restoredSnapshotRows,
    required this.missingSnapshotFiles,
    required this.unknownSnapshotFiles,
  }) : entryCounts = Map<String, int>.unmodifiable(entryCounts),
       safeMessages = List<String>.unmodifiable(safeMessages);

  final String taskId;

  /// Persisted `agent_tasks.status`, or null when the task row is gone.
  final String? taskStatus;

  /// Journal entry count per `JournalEntryStatus` value.
  ///
  /// Stored unmodifiable, so later changes to the caller's map never affect it.
  final Map<String, int> entryCounts;

  /// Approved failure messages, deduplicated and capped by the reader.
  ///
  /// Stored unmodifiable, so later changes to the caller's list never affect it.
  final List<String> safeMessages;

  /// Snapshot rows whose saved backup is still required for recovery.
  final int unrestoredSnapshotRows;

  /// Snapshot rows that were already restored and are not required backups.
  final int restoredSnapshotRows;

  /// Total snapshot rows recorded for the task.
  ///
  /// Only [unrestoredSnapshotRows] are probed for file availability; restored
  /// rows must never be described as backups still available for recovery.
  int get snapshotRows => unrestoredSnapshotRows + restoredSnapshotRows;

  /// Required snapshot files that were checked and are absent.
  final int missingSnapshotFiles;

  /// Required snapshot files whose availability or safety is unconfirmed.
  final int unknownSnapshotFiles;

  int count(String status) => entryCounts[status] ?? 0;

  int get pendingCount => count(JournalEntryStatus.pending);
  int get reversingCount => count(JournalEntryStatus.reversing);
  int get failedCount => count(JournalEntryStatus.failed);
  int get skippedCount => count(JournalEntryStatus.skipped);

  int get totalEntries =>
      entryCounts.values.fold(0, (sum, value) => sum + value);

  /// Whether anything recovery-related exists for this task.
  ///
  /// A task with no entries, no snapshots, and no reports has nothing to show.
  bool get hasRecoveryData =>
      totalEntries > 0 || snapshotRows > 0 || safeMessages.isNotEmpty;

  RecoveryState get state {
    if (failedCount > 0) return RecoveryState.blocked;
    if (reversingCount > 0) return RecoveryState.interrupted;
    if (pendingCount > 0) return RecoveryState.pending;
    return RecoveryState.complete;
  }

  /// Whether this interrupted task has `pending` actions whose actual outcome
  /// cannot be proven from the journal alone (for example, the process crashed
  /// after a write succeeded but before completion was recorded).
  ///
  /// Uncertain actions must never be automatically repeated or reversed.
  bool get hasUncertainActions =>
      pendingCount > 0 && taskStatus == AgentTaskStatus.interrupted;

  /// Snapshot availability is reported separately from journal recovery.
  ///
  /// A missing or unchecked backup never proves that an action was reversed.
  bool get hasSnapshotAttention =>
      missingSnapshotFiles > 0 || unknownSnapshotFiles > 0;

  bool get needsAttention =>
      state != RecoveryState.complete || hasSnapshotAttention;
}
