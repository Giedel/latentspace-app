import 'package:drift/drift.dart' show Value;
import 'package:uuid/uuid.dart';

import '../ai/agent/agent_status.dart';
import '../database/app_database.dart';
import '../database/daos/domain_action_journal_dao.dart';
import '../database/daos/reversal_failure_report_dao.dart';
import 'reversal_handler.dart';
import 'reversal_handler_registry.dart';
import 'reversal_service.dart';

/// Verified outcome of one claimed journal entry.
enum _EntryOutcome { reversed, skipped, failed, unresolved }

/// Journal-backed implementation of [ReversalService].
///
/// The safety rules this class must follow are documented on
/// [ReversalService]. Handlers perform domain work outside any database
/// transaction; only the claim and the finalization are transactional.
class JournalReversalService implements ReversalService, TaskRecoveryService {
  JournalReversalService({
    required DomainActionJournalDao journal,
    required ReversalFailureReportDao reports,
    required ReversalHandlerRegistry handlers,
    Uuid? uuid,
    DateTime Function()? clock,
  }) : _journal = journal, // ignore: prefer_initializing_formals
       _reports = reports, // ignore: prefer_initializing_formals
       _handlers = handlers, // ignore: prefer_initializing_formals
       _uuid = uuid ?? const Uuid(),
       _clock = clock ?? DateTime.now;

  final DomainActionJournalDao _journal;
  final ReversalFailureReportDao _reports;
  final ReversalHandlerRegistry _handlers;
  final Uuid _uuid;
  final DateTime Function() _clock;

  @override
  Future<ReversalSummary> reverseTaskActions({
    required String taskId,
    String? conversationId,
  }) async {
    final entries = await _journal.getForTask(taskId);
    var reversed = 0;
    var skipped = 0;
    var failed = 0;
    var unresolved = 0;

    for (final entry in entries.reversed) {
      try {
        final fresh = await _journal.findById(entry.id);
        if (fresh == null) continue;
        if (fresh.taskId != taskId) {
          unresolved++;
          continue;
        }
        if (fresh.status != JournalEntryStatus.pending) {
          if (fresh.status == JournalEntryStatus.skipped) {
            final resolved = await _finalizeResolvedEntry(
              entry: fresh,
              taskId: taskId,
              conversationId: conversationId,
            );
            if (resolved) {
              skipped++;
            } else {
              unresolved++;
            }
          } else {
            // Failed entries are preserved for recovery and reversing entries
            // may be mid-reversal: neither is retried automatically.
            unresolved++;
          }
          continue;
        }
        final claimed = await _journal.claimForReversal(
          id: fresh.id,
          taskId: taskId,
        );
        if (claimed == null) {
          // Another caller claimed it or its state changed; never call a
          // handler without a successful claim.
          unresolved++;
          continue;
        }
        switch (await _processClaimedEntry(
          claimed: claimed,
          taskId: taskId,
          conversationId: conversationId,
        )) {
          case _EntryOutcome.reversed:
            reversed++;
          case _EntryOutcome.skipped:
            skipped++;
          case _EntryOutcome.failed:
            failed++;
          case _EntryOutcome.unresolved:
            unresolved++;
        }
      } catch (_) {
        // A database error while handling one entry must not stop others.
        unresolved++;
      }
    }

    return _summary(
      entries: entries.length,
      reversed: reversed,
      skipped: skipped,
      failed: failed,
      unresolved: unresolved,
    );
  }

  /// Explicitly retries the preserved entries of one task.
  ///
  /// This is the user-initiated counterpart of [reverseTaskActions] for
  /// entries left `failed` (a prior attempt did not complete safely) or
  /// `reversing` (an attempt was interrupted). It never touches `pending`
  /// entries, which belong to the cancelled-task cleanup path, and it is never
  /// invoked automatically.
  ///
  /// Each entry is claimed only while its exact status and attempt count still
  /// match the values that were read, so a stale screen or a competing caller
  /// can never run the same attempt twice. Handlers check the live domain
  /// state, so newer user changes are kept instead of overwritten.
  @override
  Future<ReversalSummary> recoverTaskActions({
    required String taskId,
    String? conversationId,
  }) async {
    final entries = await _journal.getForTask(taskId);
    var reversed = 0;
    var skipped = 0;
    var failed = 0;
    var unresolved = 0;

    for (final entry in entries.reversed) {
      try {
        final fresh = await _journal.findById(entry.id);
        if (fresh == null) continue;
        if (fresh.taskId != taskId) {
          unresolved++;
          continue;
        }
        // Pending and resolved entries belong to other paths: recovery only
        // reports on preserved entries.
        if (fresh.status != JournalEntryStatus.failed &&
            fresh.status != JournalEntryStatus.reversing) {
          continue;
        }
        final claimed = await _journal.claimForRecovery(
          id: fresh.id,
          taskId: taskId,
          expectedStatus: fresh.status,
          expectedAttempts: fresh.attempts,
        );
        if (claimed == null) {
          unresolved++;
          continue;
        }
        switch (await _processClaimedEntry(
          claimed: claimed,
          taskId: taskId,
          conversationId: conversationId,
        )) {
          case _EntryOutcome.reversed:
            reversed++;
          case _EntryOutcome.skipped:
            skipped++;
          case _EntryOutcome.failed:
            failed++;
          case _EntryOutcome.unresolved:
            unresolved++;
        }
      } catch (_) {
        unresolved++;
      }
    }

    return _summary(
      entries: entries.length,
      reversed: reversed,
      skipped: skipped,
      failed: failed,
      unresolved: unresolved,
    );
  }

  /// Runs the handler for one successfully claimed entry and records its
  /// verified outcome.
  Future<_EntryOutcome> _processClaimedEntry({
    required DomainActionJournalEntry claimed,
    required String taskId,
    required String? conversationId,
  }) async {
    final handler = _handlers.handlerFor(claimed.domain);
    if (handler == null || !handler.supports(claimed)) {
      final resolved = await _finalizeWithReport(
        claimed: claimed,
        taskId: taskId,
        conversationId: conversationId,
        outcome: JournalEntryStatus.skipped,
        reasonCode: handler == null
            ? 'handler_unavailable'
            : 'unsupported_action',
        safeMessage: 'No reversal handler could undo this action.',
      );
      return resolved ? _EntryOutcome.skipped : _EntryOutcome.unresolved;
    }
    ReversalResult result;
    try {
      result = await handler.reverse(claimed);
    } catch (_) {
      result = ReversalResult.failed(
        reasonCode: 'handler_error',
        safeMessage: 'The reversal handler did not complete safely.',
      );
    }
    if (result.outcome == ReversalOutcome.reversed) {
      return await _finalizeReversed(claimed: claimed, taskId: taskId)
          ? _EntryOutcome.reversed
          : _EntryOutcome.unresolved;
    }
    final outcome = result.outcome == ReversalOutcome.skipped
        ? JournalEntryStatus.skipped
        : JournalEntryStatus.failed;
    final resolved = await _finalizeWithReport(
      claimed: claimed,
      taskId: taskId,
      conversationId: conversationId,
      outcome: outcome,
      reasonCode: ReversalResult.sanitizeReasonCode(result.reasonCode),
      safeMessage: ReversalResult.sanitizeSafeMessage(result.safeMessage),
    );
    if (!resolved) return _EntryOutcome.unresolved;
    return outcome == JournalEntryStatus.skipped
        ? _EntryOutcome.skipped
        : _EntryOutcome.failed;
  }

  ReversalSummary _summary({
    required int entries,
    required int reversed,
    required int skipped,
    required int failed,
    required int unresolved,
  }) {
    final summary = ReversalSummary(
      reversed: reversed,
      skipped: skipped,
      failed: failed,
      unresolved: unresolved,
    );
    assert(
      summary.reversed +
              summary.skipped +
              summary.failed +
              summary.unresolved <=
          entries,
      'Summary counters must be bounded by the entries processed',
    );
    return summary;
  }

  /// Whether [fresh] is still the exact entry this caller may finalize.
  ///
  /// Ownership, status, and attempt count are all re-checked inside the
  /// finalization transaction so a stale or foreign claim is never applied.
  bool _canFinalize(
    DomainActionJournalEntry fresh, {
    required DomainActionJournalEntry claimed,
    required String taskId,
    required Set<String> allowedStatuses,
  }) {
    return fresh.taskId == taskId &&
        allowedStatuses.contains(fresh.status) &&
        fresh.attempts == claimed.attempts;
  }

  /// Resolves and deletes one successfully reversed entry.
  ///
  /// The guard re-checks ownership, status, and attempt count so a stale or
  /// foreign claim can never be finalized.
  Future<bool> _finalizeReversed({
    required DomainActionJournalEntry claimed,
    required String taskId,
  }) async {
    try {
      return await _journal.transaction(() async {
        final fresh = await _journal.findById(claimed.id);
        if (fresh == null ||
            !_canFinalize(
              fresh,
              claimed: claimed,
              taskId: taskId,
              allowedStatuses: const {JournalEntryStatus.reversing},
            )) {
          return false;
        }
        await _journal.updateStatus(
          claimed.id,
          status: JournalEntryStatus.reversing,
          resolvedAt: _clock(),
        );
        final deleted = await _journal.deleteEntry(claimed.id);
        if (deleted != 1) {
          throw StateError('Resolved journal entry could not be deleted');
        }
        return true;
      });
    } catch (_) {
      return false;
    }
  }

  /// Saves a durable failure report and records the outcome.
  ///
  /// A `skipped` outcome is resolved and deleted: the action was either
  /// already undone or deliberately kept. A `failed` outcome writes the report
  /// and marks the entry failed without resolving or deleting it, so its prior
  /// and expected state JSON survives for recovery. The report and the status
  /// change commit together. A crash or database failure leaves the entry
  /// `reversing`; it is never retried automatically.
  Future<bool> _finalizeWithReport({
    required DomainActionJournalEntry claimed,
    required String taskId,
    required String? conversationId,
    required String outcome,
    required String reasonCode,
    required String safeMessage,
  }) async {
    try {
      return await _journal.transaction(() async {
        final fresh = await _journal.findById(claimed.id);
        if (fresh == null ||
            !_canFinalize(
              fresh,
              claimed: claimed,
              taskId: taskId,
              allowedStatuses: const {JournalEntryStatus.reversing},
            )) {
          return false;
        }
        final now = _clock();
        await _insertReport(
          entry: claimed,
          taskId: taskId,
          conversationId: conversationId,
          outcome: outcome,
          reasonCode: reasonCode,
          safeMessage: safeMessage,
          now: now,
        );
        final isSkipped = outcome == JournalEntryStatus.skipped;
        await _journal.updateStatus(
          claimed.id,
          status: outcome,
          resolvedAt: isSkipped ? now : null,
          errorDetails: 'Reversal did not complete',
        );
        if (!isSkipped) {
          return true;
        }
        final deleted = await _journal.deleteEntry(claimed.id);
        if (deleted != 1) {
          throw StateError('Resolved journal entry could not be deleted');
        }
        return true;
      });
    } catch (_) {
      return false;
    }
  }

  /// Saves a durable report for an already resolved skipped entry, then
  /// deletes it.
  ///
  /// Failed entries never reach this path: they are preserved for recovery.
  /// The fixed reason and message never expose earlier raw error text.
  Future<bool> _finalizeResolvedEntry({
    required DomainActionJournalEntry entry,
    required String taskId,
    required String? conversationId,
  }) async {
    try {
      return await _journal.transaction(() async {
        final fresh = await _journal.findById(entry.id);
        if (fresh == null ||
            !_canFinalize(
              fresh,
              claimed: entry,
              taskId: taskId,
              allowedStatuses: const {JournalEntryStatus.skipped},
            )) {
          return false;
        }
        final now = _clock();
        await _insertReport(
          entry: fresh,
          taskId: taskId,
          conversationId: conversationId,
          outcome: fresh.status,
          reasonCode: 'prior_resolution',
          safeMessage:
              'A previous reversal attempt left this action unresolved.',
          now: now,
        );
        if (fresh.resolvedAt == null) {
          await _journal.updateStatus(
            fresh.id,
            status: fresh.status,
            resolvedAt: now,
          );
        }
        final deleted = await _journal.deleteEntry(fresh.id);
        if (deleted != 1) {
          throw StateError('Resolved journal entry could not be deleted');
        }
        return true;
      });
    } catch (_) {
      return false;
    }
  }

  /// Writes one minimal, safe failure report.
  Future<void> _insertReport({
    required DomainActionJournalEntry entry,
    required String taskId,
    required String? conversationId,
    required String outcome,
    required String reasonCode,
    required String safeMessage,
    required DateTime now,
  }) {
    return _reports.insertReport(
      ReversalFailureReportsCompanion.insert(
        id: _uuid.v4(),
        taskId: taskId,
        conversationId: Value(conversationId),
        domain: entry.domain,
        action: entry.action,
        targetId: entry.targetId,
        outcome: outcome,
        reasonCode: reasonCode,
        safeMessage: safeMessage,
        createdAt: now,
      ),
    );
  }
}
