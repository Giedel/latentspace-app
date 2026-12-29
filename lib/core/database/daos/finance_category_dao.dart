import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables/finance_categories_table.dart';

part 'finance_category_dao.g.dart';

/// Persistence access for finance categories.
///
/// Name uniqueness, merging, and default-category policy belong to the Finance
/// domain service; this DAO only performs typed reads and writes.
@DriftAccessor(tables: [FinanceCategories])
class FinanceCategoryDao extends DatabaseAccessor<AppDatabase>
    with _$FinanceCategoryDaoMixin {
  FinanceCategoryDao(super.db);

  /// Deterministic ordering: name first, then id for equal names.
  List<OrderingTerm Function($FinanceCategoriesTable)> get _byName => [
    (t) => OrderingTerm.asc(t.name),
    (t) => OrderingTerm.asc(t.id),
  ];

  Future<void> insertCategory(FinanceCategoriesCompanion category) =>
      into(financeCategories).insert(category);

  /// Writes [changes] to [id]. Returns 0 when the row is missing or deleted.
  Future<int> updateCategory(String id, FinanceCategoriesCompanion changes) =>
      (update(
        financeCategories,
      )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).write(changes);

  /// Returns the category regardless of its soft-delete state, or null.
  Future<FinanceCategory?> findById(String id) => (select(
    financeCategories,
  )..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<List<FinanceCategory>> getActiveCategories({
    int? limit,
    int offset = 0,
  }) {
    final query = select(financeCategories)
      ..where((t) => t.deletedAt.isNull())
      ..orderBy(_byName);
    if (limit != null) query.limit(limit, offset: offset);
    return query.get();
  }

  /// Soft-deleted rows, most recently deleted first.
  Future<List<FinanceCategory>> getDeletedCategories({int? limit}) {
    final query = select(financeCategories)
      ..where((t) => t.deletedAt.isNotNull())
      ..orderBy([
        (t) => OrderingTerm.desc(t.deletedAt),
        (t) => OrderingTerm.asc(t.id),
      ]);
    if (limit != null) query.limit(limit);
    return query.get();
  }

  /// Marks an active category deleted. Returns 0 when it is missing or already
  /// deleted.
  Future<int> softDeleteCategory(String id, {required DateTime deletedAt}) {
    return (update(
      financeCategories,
    )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).write(
      FinanceCategoriesCompanion(
        deletedAt: Value(deletedAt),
        updatedAt: Value(deletedAt),
      ),
    );
  }

  /// Erases a soft-deleted row for good. Returns 0 when it is missing or
  /// active, so an active row can never be erased by mistake.
  Future<int> permanentlyDeleteCategory(String id) => (delete(
    financeCategories,
  )..where((t) => t.id.equals(id) & t.deletedAt.isNotNull())).go();

  /// Clears the soft-delete marker. Returns 0 when the category is missing or
  /// already active.
  Future<int> restoreCategory(String id, {required DateTime updatedAt}) {
    return (update(
      financeCategories,
    )..where((t) => t.id.equals(id) & t.deletedAt.isNotNull())).write(
      FinanceCategoriesCompanion(
        deletedAt: const Value(null),
        updatedAt: Value(updatedAt),
      ),
    );
  }
}
