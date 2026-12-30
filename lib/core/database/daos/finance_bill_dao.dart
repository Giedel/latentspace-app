import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables/finance_bills_table.dart';

part 'finance_bill_dao.g.dart';

/// Persistence access for recurring bills.
@DriftAccessor(tables: [FinanceBills])
class FinanceBillDao extends DatabaseAccessor<AppDatabase>
    with _$FinanceBillDaoMixin {
  FinanceBillDao(super.db);

  Future<void> insertBill(FinanceBillsCompanion row) =>
      into(financeBills).insert(row);

  /// Writes [changes] to [id]. Returns 0 when the row is missing or deleted.
  Future<int> updateBill(String id, FinanceBillsCompanion changes) => (update(
    financeBills,
  )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).write(changes);

  /// Returns the row regardless of its soft-delete state, or null.
  Future<FinanceBill?> findById(String id) =>
      (select(financeBills)..where((t) => t.id.equals(id))).getSingleOrNull();

  /// Active rows, soonest due first.
  Future<List<FinanceBill>> getActiveBills({int? limit}) {
    final query = select(financeBills)
      ..where((t) => t.deletedAt.isNull())
      ..orderBy([
        (t) => OrderingTerm.asc(t.nextDueOn),
        (t) => OrderingTerm.asc(t.id),
      ]);
    if (limit != null) query.limit(limit);
    return query.get();
  }

  /// Soft-deleted rows, most recently deleted first.
  Future<List<FinanceBill>> getDeletedBills({int? limit}) {
    final query = select(financeBills)
      ..where((t) => t.deletedAt.isNotNull())
      ..orderBy([
        (t) => OrderingTerm.desc(t.deletedAt),
        (t) => OrderingTerm.asc(t.id),
      ]);
    if (limit != null) query.limit(limit);
    return query.get();
  }

  /// Marks an active row deleted. Returns 0 when it is missing or already
  /// deleted.
  Future<int> softDeleteBill(String id, {required DateTime deletedAt}) =>
      updateBill(
        id,
        FinanceBillsCompanion(
          deletedAt: Value(deletedAt),
          updatedAt: Value(deletedAt),
        ),
      );

  /// Clears the soft-delete marker. Returns 0 when the row is missing or
  /// already active.
  Future<int> restoreBill(String id, {required DateTime updatedAt}) =>
      (update(
        financeBills,
      )..where((t) => t.id.equals(id) & t.deletedAt.isNotNull())).write(
        FinanceBillsCompanion(
          deletedAt: const Value(null),
          updatedAt: Value(updatedAt),
        ),
      );

  /// Erases a soft-deleted row for good. Returns 0 when it is missing or
  /// active, so an active row can never be erased by mistake.
  Future<int> permanentlyDeleteBill(String id) => (delete(
    financeBills,
  )..where((t) => t.id.equals(id) & t.deletedAt.isNotNull())).go();
}
