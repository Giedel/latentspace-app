import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables/finance_budgets_table.dart';

part 'finance_budget_dao.g.dart';

/// Persistence access for finance budgets.
///
/// The database allows one active budget per category through a partial unique
/// index. Budget policy and over-limit warnings belong to the Finance domain
/// service; this DAO only performs typed reads and writes.
@DriftAccessor(tables: [FinanceBudgets])
class FinanceBudgetDao extends DatabaseAccessor<AppDatabase>
    with _$FinanceBudgetDaoMixin {
  FinanceBudgetDao(super.db);

  /// Deterministic ordering: newest budget first, then id.
  List<OrderingTerm Function($FinanceBudgetsTable)> get _newestFirst => [
    (t) => OrderingTerm.desc(t.createdAt),
    (t) => OrderingTerm.asc(t.id),
  ];

  /// Throws a [SqliteException] when an active budget already exists for the
  /// same category.
  Future<void> insertBudget(FinanceBudgetsCompanion budget) =>
      into(financeBudgets).insert(budget);

  /// Writes [changes] to [id]. Returns 0 when the row is missing or deleted.
  Future<int> updateBudget(String id, FinanceBudgetsCompanion changes) =>
      (update(
        financeBudgets,
      )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).write(changes);

  /// Returns the budget regardless of its soft-delete state, or null.
  Future<FinanceBudget?> findById(String id) =>
      (select(financeBudgets)..where((t) => t.id.equals(id))).getSingleOrNull();

  /// The single active budget for [categoryId], or null.
  Future<FinanceBudget?> findActiveBudgetForCategory(String categoryId) =>
      (select(financeBudgets)..where(
            (t) => t.deletedAt.isNull() & t.categoryId.equals(categoryId),
          ))
          .getSingleOrNull();

  Future<List<FinanceBudget>> getActiveBudgets({int? limit, int offset = 0}) {
    final query = select(financeBudgets)
      ..where((t) => t.deletedAt.isNull())
      ..orderBy(_newestFirst);
    if (limit != null) query.limit(limit, offset: offset);
    return query.get();
  }

  /// Soft-deleted rows, most recently deleted first.
  Future<List<FinanceBudget>> getDeletedBudgets({int? limit}) {
    final query = select(financeBudgets)
      ..where((t) => t.deletedAt.isNotNull())
      ..orderBy([
        (t) => OrderingTerm.desc(t.deletedAt),
        (t) => OrderingTerm.asc(t.id),
      ]);
    if (limit != null) query.limit(limit);
    return query.get();
  }

  /// Marks an active budget deleted. Returns 0 when it is missing or already
  /// deleted.
  Future<int> softDeleteBudget(String id, {required DateTime deletedAt}) {
    return (update(
      financeBudgets,
    )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).write(
      FinanceBudgetsCompanion(
        deletedAt: Value(deletedAt),
        updatedAt: Value(deletedAt),
      ),
    );
  }

  /// Erases a soft-deleted row for good. Returns 0 when it is missing or
  /// active, so an active row can never be erased by mistake.
  Future<int> permanentlyDeleteBudget(String id) => (delete(
    financeBudgets,
  )..where((t) => t.id.equals(id) & t.deletedAt.isNotNull())).go();

  /// Erases the soft-deleted budgets of one category for good.
  Future<int> permanentlyDeleteBudgetsOf(String categoryId) =>
      (delete(financeBudgets)..where(
            (t) => t.categoryId.equals(categoryId) & t.deletedAt.isNotNull(),
          ))
          .go();

  /// Clears the soft-delete marker. Returns 0 when the budget is missing or
  /// already active. Throws a [SqliteException] when another active budget
  /// already exists for the same category.
  Future<int> restoreBudget(String id, {required DateTime updatedAt}) {
    return (update(
      financeBudgets,
    )..where((t) => t.id.equals(id) & t.deletedAt.isNotNull())).write(
      FinanceBudgetsCompanion(
        deletedAt: const Value(null),
        updatedAt: Value(updatedAt),
      ),
    );
  }
}
