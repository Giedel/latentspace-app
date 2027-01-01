import 'dart:async';

import '../ai/agent/agent_status.dart';
import '../ai/agent/tools/tool_outcome.dart';
import '../conversations/conversation_status.dart';
import '../database/app_database.dart';
import '../database/daos/agent_task_dao.dart';
import '../database/daos/agent_tool_call_dao.dart';
import '../database/daos/conversation_dao.dart';
import '../database/daos/domain_action_journal_dao.dart';
import '../database/daos/file_snapshot_dao.dart';
import '../filesystem/filesystem_action_state.dart';
import '../filesystem/snapshot_storage.dart';
import '../reversal/reversal_service.dart';
import 'cancellation_cleanup_result.dart';

/// Ready-to-use cleanup for one workspace-backed run.
///
/// [snapshotStorage] must be the same snapshot store the task's snapshots were
/// written to, so discarding a snapshot file is verified against its owner.
typedef CancellationCleanupHandle = ({
  CancelledInteractionCleanup cleanup,
  SnapshotStorage snapshotStorage,
});

/// One message link checked against the cancelled task that owns it.
class _MessageOwnership {
  const _MessageOwnership.none() : messageId = null, detail = null;

  const _MessageOwnership.owned(this.messageId) : detail = null;

  const _MessageOwnership.rejected(this.detail) : messageId = null;

  final String? messageId;
  final String? detail;

  bool get isOwned => detail == null;
  bool get exists => messageId != null;
}

/// Removes the persisted history of one cancelled Agent Task.
///
/// The service is deliberately narrow:
/// - only a persisted `cancelled` task is eligible;
/// - reversal runs first through the existing [ReversalService];
/// - the task and its messages are kept while blocking or unresolved journal
///   entries, legacy snapshots, or missing snapshot storage make cleanup
///   unproven;
/// - they are also kept when a completed change cannot be undone, and the
///   result names that change;
/// - snapshot storage is discarded only for the owning task, and only after
///   reversal is resolved;
/// - the linked messages and the task are removed in one database
///   transaction that re-checks every safety condition.
///
/// It never writes journal entries or failure reports, never touches the
/// conversation itself, and never claims an action was reversed.
class CancelledInteractionCleanup {
  CancelledInteractionCleanup({
    required AgentTaskDao tasks,
    required ConversationDao messages,
    required DomainActionJournalDao journal,
    required FileSnapshotDao snapshots,
    required ReversalService reversal,
    required this._toolCalls,
  }) : _tasks = tasks, // ignore: prefer_initializing_formals
       _messages = messages, // ignore: prefer_initializing_formals
       _journal = journal, // ignore: prefer_initializing_formals
       _snapshots = snapshots, // ignore: prefer_initializing_formals
       _reversal = reversal; // ignore: prefer_initializing_formals

  final AgentTaskDao _tasks;
  final ConversationDao _messages;
  final DomainActionJournalDao _journal;
  final FileSnapshotDao _snapshots;
  final ReversalService _reversal;
  final AgentToolCallDao _toolCalls;

  /// The changing tools that write a journal, so [ReversalService] undoes them.
  ///
  /// Every other changing tool is reported as kept. A new tool is therefore
  /// reported until it is added here, which is the safe mistake to make.
  static const _undoableTools = {
    'create_note',
    'update_note',
    'delete_note',
    'create_file',
    'edit_file',
    'organize_files',
  };

  /// Serializes cleanup per task across every service instance in this
  /// isolate, so two callers never discard the same snapshot or double-count.
  static final Map<String, Future<void>> _taskTails = {};

  /// Cleans [taskId] and returns an honest summary.
  ///
  /// [snapshotStorage] is the workspace-scoped store; it is required only when
  /// the task still owns snapshot rows.
  Future<CancellationCleanupResult> cleanUp({
    required String taskId,
    SnapshotStorage? snapshotStorage,
  }) {
    return _serialized(
      taskId,
      () => _cleanUp(taskId: taskId, snapshotStorage: snapshotStorage),
    );
  }

  Future<T> _serialized<T>(String taskId, Future<T> Function() action) async {
    final previous = _taskTails[taskId] ?? Future<void>.value();
    final gate = Completer<void>();
    _taskTails[taskId] = gate.future;
    await previous;
    try {
      return await action();
    } finally {
      gate.complete();
      if (identical(_taskTails[taskId], gate.future)) {
        _taskTails.remove(taskId);
      }
    }
  }

  Future<CancellationCleanupResult> _cleanUp({
    required String taskId,
    SnapshotStorage? snapshotStorage,
  }) async {
    final task = await _tasks.findById(taskId);
    if (task == null) {
      return CancellationCleanupResult(
        taskId: taskId,
        status: CancellationCleanupStatus.alreadyCleaned,
      );
    }
    if (task.status != AgentTaskStatus.cancelled) {
      return CancellationCleanupResult(
        taskId: taskId,
        status: CancellationCleanupStatus.notCancelled,
      );
    }

    // Captured before reversal: an unrestored snapshot on a task that never
    // had journal entries is legacy recovery data, not a resolved action.
    final entriesBeforeReversal = await _journal.getForTask(taskId);

    final ReversalSummary reversal;
    try {
      reversal = await _reversal.reverseTaskActions(
        taskId: taskId,
        conversationId: task.conversationId,
      );
    } catch (_) {
      return CancellationCleanupResult(
        taskId: taskId,
        status: CancellationCleanupStatus.preservedForRecovery,
        preservedJournalEntries: entriesBeforeReversal.length,
        detail: 'reversal_failed',
      );
    }

    final afterReversal = await _tasks.findById(taskId);
    if (afterReversal == null) {
      return CancellationCleanupResult(
        taskId: taskId,
        status: CancellationCleanupStatus.alreadyCleaned,
        reversal: reversal,
      );
    }
    if (afterReversal.status != AgentTaskStatus.cancelled) {
      return CancellationCleanupResult(
        taskId: taskId,
        status: CancellationCleanupStatus.notCancelled,
        reversal: reversal,
      );
    }

    final entries = await _journal.getForTask(taskId);
    final hasBlocking = entries.any(
      (entry) => JournalEntryStatus.blocking.contains(entry.status),
    );
    if (reversal.failed > 0 || reversal.unresolved > 0 || hasBlocking) {
      return CancellationCleanupResult(
        taskId: taskId,
        status: CancellationCleanupStatus.preservedForRecovery,
        reversal: reversal,
        preservedJournalEntries: entries.length,
        detail: 'blocking_journal_entries',
      );
    }
    if (entries.isNotEmpty) {
      // Resolved-but-undeleted entries still reference their recorded state.
      return CancellationCleanupResult(
        taskId: taskId,
        status: CancellationCleanupStatus.preservedForRecovery,
        reversal: reversal,
        preservedJournalEntries: entries.length,
        detail: 'journal_entries_remaining',
      );
    }

    final remaining = await _remainingChanges(taskId);
    if (remaining.kept.isNotEmpty || remaining.unclear.isNotEmpty) {
      return CancellationCleanupResult(
        taskId: taskId,
        status: CancellationCleanupStatus.preservedForRecovery,
        reversal: reversal,
        keptChanges: remaining.kept,
        unclearChanges: remaining.unclear,
        detail: 'changes_not_undone',
      );
    }

    // Reject a provable ownership mismatch before any snapshot is discarded.
    // The final transaction repeats this validation under the write lock.
    final userBefore = await _validateMessage(
      task: task,
      messageId: task.userMessageId,
      expectedRole: ConversationRole.user,
    );
    final assistantBefore = await _validateMessage(
      task: task,
      messageId: task.assistantMessageId,
      expectedRole: ConversationRole.assistant,
    );
    if (!userBefore.isOwned || !assistantBefore.isOwned) {
      return CancellationCleanupResult(
        taskId: taskId,
        status: CancellationCleanupStatus.ownershipRejected,
        reversal: reversal,
        detail: userBefore.detail ?? assistantBefore.detail,
      );
    }

    final snapshots = (await _snapshots.getForTask(taskId))
        .where((snapshot) => snapshot.taskId == taskId)
        .toList(growable: false);
    final journalSnapshotIds = _journalLinkedSnapshotIds(entriesBeforeReversal);
    final hasUnrestoredSnapshots = snapshots.any(
      (snapshot) => snapshot.restoredAt == null,
    );

    if (journalSnapshotIds == null && hasUnrestoredSnapshots) {
      return CancellationCleanupResult(
        taskId: taskId,
        status: CancellationCleanupStatus.preservedForRecovery,
        reversal: reversal,
        preservedSnapshotRows: snapshots.length,
        detail: 'journal_metadata_invalid',
      );
    }

    // A skipped reversal means the action was deliberately not undone, for
    // example because the user changed the file. The summary does not say
    // which snapshot was skipped, so every unrestored snapshot is recovery
    // data and nothing is discarded.
    if (reversal.skipped > 0 && hasUnrestoredSnapshots) {
      return CancellationCleanupResult(
        taskId: taskId,
        status: CancellationCleanupStatus.preservedForRecovery,
        reversal: reversal,
        preservedSnapshotRows: snapshots.length,
        detail: 'reversal_skipped',
      );
    }

    final hasUnprovenSnapshots = snapshots.any((snapshot) {
      // A snapshot the reversal handler actually restored is resolved.
      if (snapshot.restoredAt != null) return false;
      // Otherwise its resolution is proven only by a captured journal entry
      // that names this exact snapshot as prior state.
      return journalSnapshotIds?.contains(snapshot.id) != true;
    });
    if (hasUnprovenSnapshots) {
      return CancellationCleanupResult(
        taskId: taskId,
        status: CancellationCleanupStatus.preservedForRecovery,
        reversal: reversal,
        preservedSnapshotRows: snapshots.length,
        detail: 'legacy_snapshots',
      );
    }

    var discardedFiles = 0;
    if (snapshots.isNotEmpty) {
      if (snapshotStorage == null) {
        return CancellationCleanupResult(
          taskId: taskId,
          status: CancellationCleanupStatus.snapshotCleanupFailed,
          reversal: reversal,
          preservedSnapshotRows: snapshots.length,
          detail: 'snapshot_storage_unavailable',
        );
      }
      for (final snapshot in snapshots) {
        try {
          if (!await snapshotStorage.exists(snapshot.snapshotPath)) continue;
          await snapshotStorage.delete(snapshot.snapshotPath);
        } catch (_) {
          return CancellationCleanupResult(
            taskId: taskId,
            status: CancellationCleanupStatus.snapshotCleanupFailed,
            reversal: reversal,
            discardedSnapshotFiles: discardedFiles,
            preservedSnapshotRows: snapshots.length,
            detail: 'snapshot_storage_delete_failed',
          );
        }
        final bool stillExists;
        try {
          stillExists = await snapshotStorage.exists(snapshot.snapshotPath);
        } catch (_) {
          return CancellationCleanupResult(
            taskId: taskId,
            status: CancellationCleanupStatus.snapshotCleanupFailed,
            reversal: reversal,
            discardedSnapshotFiles: discardedFiles,
            preservedSnapshotRows: snapshots.length,
            detail: 'snapshot_storage_verification_failed',
          );
        }
        if (stillExists) {
          return CancellationCleanupResult(
            taskId: taskId,
            status: CancellationCleanupStatus.snapshotCleanupFailed,
            reversal: reversal,
            discardedSnapshotFiles: discardedFiles,
            preservedSnapshotRows: snapshots.length,
            detail: 'snapshot_storage_still_exists',
          );
        }
        discardedFiles++;
      }
    }

    try {
      return await _finalizeTask(
        taskId: taskId,
        reversal: reversal,
        snapshotIds: snapshots
            .map((snapshot) => snapshot.id)
            .toList(growable: false),
        discardedFiles: discardedFiles,
      );
    } catch (_) {
      return CancellationCleanupResult(
        taskId: taskId,
        status: CancellationCleanupStatus.databaseCleanupFailed,
        reversal: reversal,
        discardedSnapshotFiles: discardedFiles,
        preservedSnapshotRows: snapshots.length,
        detail: 'transaction_failed',
      );
    }
  }

  /// Re-validates everything and removes the interaction in one transaction.
  ///
  /// Snapshot rows, both linked messages, and the task are deleted together or
  /// not at all. The conversation itself is never touched.
  Future<CancellationCleanupResult> _finalizeTask({
    required String taskId,
    required ReversalSummary reversal,
    required List<String> snapshotIds,
    required int discardedFiles,
  }) {
    return _tasks.transaction(() async {
      final task = await _tasks.findById(taskId);
      if (task == null) {
        return CancellationCleanupResult(
          taskId: taskId,
          status: CancellationCleanupStatus.alreadyCleaned,
          reversal: reversal,
          discardedSnapshotFiles: discardedFiles,
        );
      }
      if (task.status != AgentTaskStatus.cancelled) {
        return CancellationCleanupResult(
          taskId: taskId,
          status: CancellationCleanupStatus.notCancelled,
          reversal: reversal,
          discardedSnapshotFiles: discardedFiles,
        );
      }
      if (await _journal.hasBlockingEntries(taskId)) {
        return CancellationCleanupResult(
          taskId: taskId,
          status: CancellationCleanupStatus.preservedForRecovery,
          reversal: reversal,
          discardedSnapshotFiles: discardedFiles,
          preservedSnapshotRows: snapshotIds.length,
          detail: 'blocking_journal_entries',
        );
      }
      if ((await _journal.getForTask(taskId)).isNotEmpty) {
        return CancellationCleanupResult(
          taskId: taskId,
          status: CancellationCleanupStatus.preservedForRecovery,
          reversal: reversal,
          discardedSnapshotFiles: discardedFiles,
          preservedSnapshotRows: snapshotIds.length,
          detail: 'journal_entries_remaining',
        );
      }

      final remaining = await _remainingChanges(taskId);
      if (remaining.kept.isNotEmpty || remaining.unclear.isNotEmpty) {
        return CancellationCleanupResult(
          taskId: taskId,
          status: CancellationCleanupStatus.preservedForRecovery,
          reversal: reversal,
          discardedSnapshotFiles: discardedFiles,
          preservedSnapshotRows: snapshotIds.length,
          keptChanges: remaining.kept,
          unclearChanges: remaining.unclear,
          detail: 'changes_not_undone',
        );
      }

      // A snapshot row added after the initial list was read must not be
      // silently cascaded away with the task.
      final expectedSnapshotIds = snapshotIds.toSet();
      final currentSnapshots = await _snapshots.getForTask(taskId);
      final unexpectedSnapshots = currentSnapshots.where(
        (snapshot) =>
            snapshot.taskId == taskId &&
            !expectedSnapshotIds.contains(snapshot.id),
      );
      if (unexpectedSnapshots.isNotEmpty) {
        return CancellationCleanupResult(
          taskId: taskId,
          status: CancellationCleanupStatus.preservedForRecovery,
          reversal: reversal,
          discardedSnapshotFiles: discardedFiles,
          preservedSnapshotRows: currentSnapshots.length,
          detail: 'snapshots_appeared_during_cleanup',
        );
      }

      final user = await _validateMessage(
        task: task,
        messageId: task.userMessageId,
        expectedRole: ConversationRole.user,
      );
      final assistant = await _validateMessage(
        task: task,
        messageId: task.assistantMessageId,
        expectedRole: ConversationRole.assistant,
      );
      if (!user.isOwned || !assistant.isOwned) {
        return CancellationCleanupResult(
          taskId: taskId,
          status: CancellationCleanupStatus.ownershipRejected,
          reversal: reversal,
          discardedSnapshotFiles: discardedFiles,
          preservedSnapshotRows: snapshotIds.length,
          detail: user.detail ?? assistant.detail,
        );
      }

      var removedMessages = 0;
      if (user.exists) {
        removedMessages += await _messages.deleteMessageById(user.messageId!);
      }
      if (assistant.exists) {
        removedMessages += await _messages.deleteMessageById(
          assistant.messageId!,
        );
      }

      var removedRows = 0;
      for (final snapshotId in snapshotIds) {
        final snapshot = await _snapshots.findById(snapshotId);
        if (snapshot == null || snapshot.taskId != taskId) continue;
        removedRows += await _snapshots.deleteById(snapshotId);
      }

      final deleted = await _tasks.deleteTask(taskId);
      if (deleted != 1) {
        throw StateError('Cancelled task $taskId could not be removed');
      }

      return CancellationCleanupResult(
        taskId: taskId,
        status: CancellationCleanupStatus.cleaned,
        reversal: reversal,
        removedMessages: removedMessages,
        discardedSnapshotFiles: discardedFiles,
        removedSnapshotRows: removedRows,
      );
    });
  }

  /// Changes of the task that nothing can undo: those that were made, and those
  /// where an error left it open whether they were made.
  Future<({List<String> kept, List<String> unclear})> _remainingChanges(
    String taskId,
  ) async {
    final kept = <String>[];
    final unclear = <String>[];
    for (final call in await _toolCalls.getForTask(taskId)) {
      final result = call.resultJson;
      if ((call.riskLevel != ToolRisk.change &&
              call.riskLevel != ToolRisk.destructive) ||
          result == null ||
          _undoableTools.contains(call.toolName)) {
        continue;
      }
      if (call.errorDetails == null) {
        kept.add(call.toolName);
      } else if (outcomeOf(result)?.outcome ==
          ExecutionOutcome.outcomeUnknown) {
        unclear.add(call.toolName);
      }
    }
    return (kept: kept, unclear: unclear);
  }

  /// Proves that [messageId] belongs to [task] and to no other task.
  Future<_MessageOwnership> _validateMessage({
    required AgentTask task,
    required String? messageId,
    required String expectedRole,
  }) async {
    if (messageId == null) return const _MessageOwnership.none();
    final message = await _messages.findMessageById(messageId);
    if (message == null) return const _MessageOwnership.none();

    final conversationId = task.conversationId;
    if (conversationId == null) {
      return const _MessageOwnership.rejected('message_without_conversation');
    }
    if (message.conversationId != conversationId) {
      return const _MessageOwnership.rejected('message_conversation_mismatch');
    }
    if (message.role != expectedRole) {
      return const _MessageOwnership.rejected('message_role_mismatch');
    }
    final references = await _tasks.findTasksReferencingMessage(
      messageId,
      excludingTaskId: task.id,
    );
    if (references.isNotEmpty) {
      return const _MessageOwnership.rejected(
        'message_referenced_by_another_task',
      );
    }
    return _MessageOwnership.owned(messageId);
  }

  /// Snapshot ids named by captured filesystem journal entries.
  ///
  /// Returns null when a filesystem entry's prior state is missing or invalid:
  /// no snapshot can then be proven linked to a journaled action.
  Set<String>? _journalLinkedSnapshotIds(
    List<DomainActionJournalEntry> entries,
  ) {
    final ids = <String>{};
    for (final entry in entries) {
      if (entry.domain != FilesystemActionManifest.domainName) continue;
      final priorStateJson = entry.priorStateJson;
      if (priorStateJson == null) return null;
      try {
        final prior = FilesystemPriorManifest.decode(priorStateJson);
        for (final path in prior.paths) {
          final snapshotId = path.snapshotId;
          if (snapshotId != null) ids.add(snapshotId);
        }
      } on FormatException {
        return null;
      }
    }
    return ids;
  }
}
