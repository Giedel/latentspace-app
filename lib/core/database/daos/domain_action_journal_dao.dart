import 'package:drift/drift.dart';

import '../../ai/agent/agent_status.dart';
import '../app_database.dart';
import '../tables/domain_action_journal_table.dart';

part 'domain_action_journal_dao.g.dart';

/// Persistence access for the temporary domain action journal.
///
/// A journal entry is written in the same transaction as the domain mutation
/// it describes. It blocks deletion of its task until it is reversed or
/// converted into a durable failure report.
@DriftAccessor(tables: [DomainActionJournal])
class DomainActionJournalDao extends DatabaseAccessor<AppDatabase>
    with _$DomainActionJournalDaoMixin {
  DomainActionJournalDao(super.db);

  Future<void> insertEntry(DomainActionJournalCompanion entry) {
    return into(domainActionJournal).insert(entry);
  }

  Future<DomainActionJournalEntry?> findById(String id) {
    return (select(
      domainActionJournal,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  /// Returns a task's entries oldest-first, so callers can reverse the list
  /// and reverse actions newest-first.
  Future<List<DomainActionJournalEntry>> getForTask(String taskId) {
    return (select(domainActionJournal)
          ..where((t) => t.taskId.equals(taskId))
          ..orderBy([
            (t) => OrderingTerm.asc(t.creationOrder),
            (t) => OrderingTerm.asc(t.createdAt),
          ]))
        .get();
  }

  /// Atomically claims one pending entry for reversal.
  ///
  /// The conditional UPDATE matches only the exact [id], the owning [taskId],
  /// and the `pending` status, so at most one competing caller can claim an
  /// entry. On success the entry becomes `reversing`, its attempt count is
  /// incremented by the same statement, and the claimed row is returned.
  /// Returns null when the claim did not apply.
  Future<DomainActionJournalEntry?> claimForReversal({
    required String id,
    required String taskId,
  }) {
    return transaction(() async {
      final changed = await customUpdate(
        'UPDATE domain_action_journal '
        'SET status = ?, attempts = attempts + 1, updated_at = ? '
        'WHERE id = ? AND task_id = ? AND status = ?',
        variables: [
          Variable.withString(JournalEntryStatus.reversing),
          Variable.withDateTime(DateTime.now()),
          Variable.withString(id),
          Variable.withString(taskId),
          Variable.withString(JournalEntryStatus.pending),
        ],
        updates: {domainActionJournal},
      );
      if (changed != 1) return null;
      return findById(id);
    });
  }

  /// Atomically claims one preserved entry for an explicit recovery attempt.
  ///
  /// Only a `failed` or `reversing` entry can be recovered. The conditional
  /// UPDATE matches the exact [id], the owning [taskId], the
  /// [expectedStatus], and the [expectedAttempts] count that the caller read,
  /// so a stale view or a competing caller can never run the same attempt
  /// twice. On success the entry becomes `reversing` and its attempt count is
  /// incremented by the same statement.
  Future<DomainActionJournalEntry?> claimForRecovery({
    required String id,
    required String taskId,
    required String expectedStatus,
    required int expectedAttempts,
  }) {
    if (expectedStatus != JournalEntryStatus.failed &&
        expectedStatus != JournalEntryStatus.reversing) {
      throw ArgumentError.value(
        expectedStatus,
        'expectedStatus',
        'Recovery only claims preserved entries',
      );
    }
    return transaction(() async {
      final changed = await customUpdate(
        'UPDATE domain_action_journal '
        'SET status = ?, attempts = attempts + 1, updated_at = ? '
        'WHERE id = ? AND task_id = ? AND status = ? AND attempts = ?',
        variables: [
          Variable.withString(JournalEntryStatus.reversing),
          Variable.withDateTime(DateTime.now()),
          Variable.withString(id),
          Variable.withString(taskId),
          Variable.withString(expectedStatus),
          Variable.withInt(expectedAttempts),
        ],
        updates: {domainActionJournal},
      );
      if (changed != 1) return null;
      return findById(id);
    });
  }

  Future<List<DomainActionJournalEntry>> getByStatuses(
    Iterable<String> statuses,
  ) {
    return (select(domainActionJournal)
          ..where((t) => t.status.isIn(statuses.toList()))
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
        .get();
  }

  /// Whether [taskId] still has entries that must not be deleted.
  Future<bool> hasBlockingEntries(String taskId) async {
    final row =
        await (selectOnly(domainActionJournal)
              ..addColumns([domainActionJournal.id])
              ..where(
                domainActionJournal.taskId.equals(taskId) &
                    domainActionJournal.status.isIn(
                      JournalEntryStatus.blocking.toList(),
                    ),
              )
              ..limit(1))
            .getSingleOrNull();
    return row != null;
  }

  /// Updates an entry's reversal state.
  ///
  /// The attempt counter is read-modify-write; only one agent task is active at
  /// a time, so this is not concurrent in normal execution.
  Future<int> updateStatus(
    String id, {
    required String status,
    bool incrementAttempts = false,
    DateTime? resolvedAt,
    String? errorDetails,
  }) async {
    final current = await findById(id);
    if (current == null) return 0;
    return (update(domainActionJournal)..where((t) => t.id.equals(id))).write(
      DomainActionJournalCompanion(
        status: Value(status),
        attempts: incrementAttempts
            ? Value(current.attempts + 1)
            : const Value.absent(),
        resolvedAt: resolvedAt == null
            ? const Value.absent()
            : Value(resolvedAt),
        errorDetails: errorDetails == null
            ? const Value.absent()
            : Value(errorDetails),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Deletes one entry only when it is resolved and no longer pending.
  ///
  /// The eligibility condition is part of the DELETE statement itself, so a
  /// pending or unresolved entry can never be removed, even by an exact id.
  Future<int> deleteEntry(String id) {
    return (delete(domainActionJournal)..where(
          (t) =>
              t.id.equals(id) &
              t.resolvedAt.isNotNull() &
              t.status.isNotIn([JournalEntryStatus.pending]),
        ))
        .go();
  }
}
