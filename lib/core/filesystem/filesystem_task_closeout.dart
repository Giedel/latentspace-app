import '../ai/agent/agent_status.dart';
import '../database/daos/agent_task_dao.dart';
import '../database/daos/domain_action_journal_dao.dart';
import '../database/daos/file_snapshot_dao.dart';
import 'filesystem_action_state.dart';
import 'snapshot_storage.dart';

/// Result of one closeout pass for a successfully completed task.
enum FilesystemCloseoutOutcome {
  /// Entries and their snapshots were removed.
  closed,

  /// The task is missing or not in the `completed` state; nothing was done.
  taskNotCompleted,

  /// Failed or reversing entries exist; everything was left for recovery.
  preservedEntries,

  /// At least one snapshot could not be removed; entries were kept.
  snapshotCleanupFailed,
}

class FilesystemCloseoutResult {
  const FilesystemCloseoutResult({
    required this.outcome,
    this.deletedEntries = 0,
    this.deletedSnapshots = 0,
    this.preservedEntries = 0,
    this.failedSnapshotDeletions = 0,
  });

  final FilesystemCloseoutOutcome outcome;
  final int deletedEntries;
  final int deletedSnapshots;
  final int preservedEntries;
  final int failedSnapshotDeletions;
}

/// Discards filesystem journal entries and snapshots of a task that completed
/// successfully.
///
/// Closeout is deliberately narrow:
/// - only a task whose persisted status is `completed` is closed;
/// - failed or reversing entries preserve everything for T13 recovery;
/// - every deletion is scoped to the owning task and re-checked inside a
///   transaction;
/// - snapshot storage is deleted before its database row, and a storage
///   failure keeps both the row and the journal entries.
class FilesystemTaskCloseout {
  FilesystemTaskCloseout({
    required DomainActionJournalDao journal,
    required FileSnapshotDao snapshots,
    required SnapshotStorage storage,
    required AgentTaskDao tasks,
    DateTime Function()? clock,
  }) : _journal = journal, // ignore: prefer_initializing_formals
       _snapshots = snapshots, // ignore: prefer_initializing_formals
       _storage = storage, // ignore: prefer_initializing_formals
       _tasks = tasks, // ignore: prefer_initializing_formals
       _clock = clock ?? DateTime.now;

  final DomainActionJournalDao _journal;
  final FileSnapshotDao _snapshots;
  final SnapshotStorage _storage;
  final AgentTaskDao _tasks;
  final DateTime Function() _clock;

  Future<FilesystemCloseoutResult> closeCompletedTask(String taskId) async {
    final task = await _tasks.findById(taskId);
    if (task == null || task.status != AgentTaskStatus.completed) {
      return const FilesystemCloseoutResult(
        outcome: FilesystemCloseoutOutcome.taskNotCompleted,
      );
    }

    final entries = (await _journal.getForTask(taskId))
        .where((entry) => entry.domain == FilesystemActionManifest.domainName)
        .toList(growable: false);
    final preserved = entries
        .where(
          (entry) =>
              entry.status == JournalEntryStatus.failed ||
              entry.status == JournalEntryStatus.reversing,
        )
        .length;
    if (preserved > 0) {
      return FilesystemCloseoutResult(
        outcome: FilesystemCloseoutOutcome.preservedEntries,
        preservedEntries: preserved,
      );
    }

    // Re-check right before destructive cleanup: a task that stopped being
    // completed must lose nothing.
    final beforeCleanup = await _tasks.findById(taskId);
    if (beforeCleanup?.status != AgentTaskStatus.completed) {
      return const FilesystemCloseoutResult(
        outcome: FilesystemCloseoutOutcome.taskNotCompleted,
      );
    }

    final taskSnapshots = await _snapshots.getForTask(taskId);
    var deletedSnapshots = 0;
    var failedDeletions = 0;
    for (final snapshot in taskSnapshots) {
      if (snapshot.taskId != taskId) continue;
      try {
        await _storage.delete(snapshot.snapshotPath);
      } catch (_) {
        failedDeletions++;
        continue;
      }
      try {
        await _snapshots.deleteById(snapshot.id);
        deletedSnapshots++;
      } catch (_) {
        failedDeletions++;
      }
    }
    if (failedDeletions > 0) {
      return FilesystemCloseoutResult(
        outcome: FilesystemCloseoutOutcome.snapshotCleanupFailed,
        deletedSnapshots: deletedSnapshots,
        failedSnapshotDeletions: failedDeletions,
      );
    }

    final now = _clock();
    var deletedEntries = 0;
    for (final entry in entries) {
      final deleted = await _journal.transaction(() async {
        final task = await _tasks.findById(taskId);
        if (task?.status != AgentTaskStatus.completed) return false;
        final fresh = await _journal.findById(entry.id);
        if (fresh == null || fresh.taskId != taskId) return false;
        if (fresh.status == JournalEntryStatus.failed ||
            fresh.status == JournalEntryStatus.reversing) {
          return false;
        }
        if (fresh.status == JournalEntryStatus.pending ||
            fresh.resolvedAt == null) {
          await _journal.updateStatus(
            fresh.id,
            status: JournalEntryStatus.skipped,
            resolvedAt: fresh.resolvedAt ?? now,
          );
        }
        return await _journal.deleteEntry(fresh.id) == 1;
      });
      if (deleted) deletedEntries++;
    }

    return FilesystemCloseoutResult(
      outcome: FilesystemCloseoutOutcome.closed,
      deletedEntries: deletedEntries,
      deletedSnapshots: deletedSnapshots,
    );
  }
}
