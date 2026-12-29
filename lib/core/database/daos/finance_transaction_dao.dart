import 'package:drift/drift.dart';

import '../app_database.dart';
import '../converters/utc_epoch_millis_converter.dart';
import '../tables/finance_transactions_table.dart';

part 'finance_transaction_dao.g.dart';

/// Persistence access for finance transactions.
///
/// Date normalization, sign policy, and summary presentation belong to the
/// Finance domain service; this DAO only performs typed reads and writes.
/// Ranges are half-open: `[from, to)`, matching the stored `occurred_at`.
@DriftAccessor(tables: [FinanceTransactions])
class FinanceTransactionDao extends DatabaseAccessor<AppDatabase>
    with _$FinanceTransactionDaoMixin {
  FinanceTransactionDao(super.db);

  /// Deterministic ordering: newest occurrence first, then id.
  List<OrderingTerm Function($FinanceTransactionsTable)> get _newestFirst => [
    (t) => OrderingTerm.desc(t.occurredAt),
    (t) => OrderingTerm.asc(t.id),
  ];

  Future<void> insertTransaction(FinanceTransactionsCompanion transaction) =>
      into(financeTransactions).insert(transaction);

  /// Writes [changes] to [id]. Returns 0 when the row is missing or deleted.
  Future<int> updateTransaction(
    String id,
    FinanceTransactionsCompanion changes,
  ) => (update(
    financeTransactions,
  )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).write(changes);

  /// Returns the transaction regardless of its soft-delete state, or null.
  Future<FinanceTransaction?> findById(String id) => (select(
    financeTransactions,
  )..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<List<FinanceTransaction>> getActiveTransactions({
    int? limit,
    int offset = 0,
  }) {
    final query = select(financeTransactions)
      ..where((t) => t.deletedAt.isNull())
      ..orderBy(_newestFirst);
    if (limit != null) query.limit(limit, offset: offset);
    return query.get();
  }

  /// Active transactions whose occurrence is in the half-open range
  /// `[from, to)`.
  Future<List<FinanceTransaction>> getTransactionsInRange(
    DateTime from,
    DateTime to, {
    int? limit,
    int offset = 0,
  }) {
    final query = select(financeTransactions)
      ..where((t) => t.deletedAt.isNull() & _occurredIn(t, from, to))
      ..orderBy(_newestFirst);
    if (limit != null) query.limit(limit, offset: offset);
    return query.get();
  }

  /// Sum of active amounts per `kind` in the half-open range `[from, to)`.
  ///
  /// Amounts are never converted: pass [currency] to total one currency.
  /// Kinds without transactions are absent from the result.
  Future<Map<String, int>> sumAmountByKind(
    DateTime from,
    DateTime to, {
    String? currency,
  }) async {
    final t = financeTransactions;
    final total = t.amountMinor.sum();
    final query = selectOnly(t)
      ..addColumns([t.kind, total])
      ..where(
        t.deletedAt.isNull() &
            _occurredIn(t, from, to) &
            _inCurrency(t, currency),
      )
      ..groupBy([t.kind]);
    final rows = await query.get();
    return {for (final row in rows) row.read(t.kind)!: row.read(total) ?? 0};
  }

  /// Sum of active amounts per category in the half-open range `[from, to)`.
  ///
  /// Amounts are never converted: pass [currency] to total one currency. The
  /// null key holds uncategorized transactions. Categories without
  /// transactions are absent from the result.
  Future<Map<String?, int>> sumAmountByCategory(
    DateTime from,
    DateTime to, {
    String? currency,
  }) async {
    final t = financeTransactions;
    final total = t.amountMinor.sum();
    final query = selectOnly(t)
      ..addColumns([t.categoryId, total])
      ..where(
        t.deletedAt.isNull() &
            _occurredIn(t, from, to) &
            _inCurrency(t, currency),
      )
      ..groupBy([t.categoryId]);
    final rows = await query.get();
    return {
      for (final row in rows) row.read(t.categoryId): row.read(total) ?? 0,
    };
  }

  /// Matches [currency] when given; matches everything otherwise.
  Expression<bool> _inCurrency($FinanceTransactionsTable t, String? currency) {
    return currency == null
        ? const Constant(true)
        : t.currency.equals(currency);
  }

  /// Matches rows in the half-open range `[from, to)`.
  Expression<bool> _occurredIn(
    $FinanceTransactionsTable t,
    DateTime from,
    DateTime to,
  ) {
    return t.occurredAt.isBiggerOrEqualValue(toUtcEpochMillis(from)) &
        t.occurredAt.isSmallerThanValue(toUtcEpochMillis(to));
  }

  /// Soft-deleted rows, most recently deleted first.
  Future<List<FinanceTransaction>> getDeletedTransactions({int? limit}) {
    final query = select(financeTransactions)
      ..where((t) => t.deletedAt.isNotNull())
      ..orderBy([
        (t) => OrderingTerm.desc(t.deletedAt),
        (t) => OrderingTerm.asc(t.id),
      ]);
    if (limit != null) query.limit(limit);
    return query.get();
  }

  /// Marks an active transaction deleted. Returns 0 when it is missing or
  /// already deleted.
  Future<int> softDeleteTransaction(String id, {required DateTime deletedAt}) {
    return (update(
      financeTransactions,
    )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).write(
      FinanceTransactionsCompanion(
        deletedAt: Value(deletedAt),
        updatedAt: Value(deletedAt),
      ),
    );
  }

  /// Erases a soft-deleted row for good. Returns 0 when it is missing or
  /// active, so an active row can never be erased by mistake.
  Future<int> permanentlyDeleteTransaction(String id) => (delete(
    financeTransactions,
  )..where((t) => t.id.equals(id) & t.deletedAt.isNotNull())).go();

  /// Clears the soft-delete marker. Returns 0 when the transaction is missing
  /// or already active.
  Future<int> restoreTransaction(String id, {required DateTime updatedAt}) {
    return (update(
      financeTransactions,
    )..where((t) => t.id.equals(id) & t.deletedAt.isNotNull())).write(
      FinanceTransactionsCompanion(
        deletedAt: const Value(null),
        updatedAt: Value(updatedAt),
      ),
    );
  }
}
