import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables/finance_goals_table.dart';

part 'finance_goal_dao.g.dart';

/// Persistence access for savings goals.
@DriftAccessor(tables: [FinanceGoals])
class FinanceGoalDao extends DatabaseAccessor<AppDatabase>
    with _$FinanceGoalDaoMixin {
  FinanceGoalDao(super.db);

  Future<void> insertGoal(FinanceGoalsCompanion row) =>
      into(financeGoals).insert(row);

  /// Writes [changes] to [id]. Returns 0 when the row is missing or deleted.
  Future<int> updateGoal(String id, FinanceGoalsCompanion changes) => (update(
    financeGoals,
  )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).write(changes);

  /// Returns the row regardless of its soft-delete state, or null.
  Future<FinanceGoal?> findById(String id) =>
      (select(financeGoals)..where((t) => t.id.equals(id))).getSingleOrNull();

  /// Active rows, oldest first.
  Future<List<FinanceGoal>> getActiveGoals({int? limit}) {
    final query = select(financeGoals)
      ..where((t) => t.deletedAt.isNull())
      ..orderBy([
        (t) => OrderingTerm.asc(t.createdAt),
        (t) => OrderingTerm.asc(t.id),
      ]);
    if (limit != null) query.limit(limit);
    return query.get();
  }

  /// Soft-deleted rows, most recently deleted first.
  Future<List<FinanceGoal>> getDeletedGoals({int? limit}) {
    final query = select(financeGoals)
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
  Future<int> softDeleteGoal(String id, {required DateTime deletedAt}) =>
      updateGoal(
        id,
        FinanceGoalsCompanion(
          deletedAt: Value(deletedAt),
          updatedAt: Value(deletedAt),
        ),
      );

  /// Clears the soft-delete marker. Returns 0 when the row is missing or
  /// already active.
  Future<int> restoreGoal(String id, {required DateTime updatedAt}) =>
      (update(
        financeGoals,
      )..where((t) => t.id.equals(id) & t.deletedAt.isNotNull())).write(
        FinanceGoalsCompanion(
          deletedAt: const Value(null),
          updatedAt: Value(updatedAt),
        ),
      );

  /// Erases a soft-deleted row for good. Returns 0 when it is missing or
  /// active, so an active row can never be erased by mistake.
  Future<int> permanentlyDeleteGoal(String id) => (delete(
    financeGoals,
  )..where((t) => t.id.equals(id) & t.deletedAt.isNotNull())).go();
}
