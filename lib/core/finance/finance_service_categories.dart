part of 'finance_service.dart';

/// Category operations of [FinanceService].
mixin _CategoryOperations on _FinanceCore {
  /// Creates a validated category and returns the stored row.
  Future<FinanceCategory> createCategory({
    String? id,
    required String name,
    required String kind,
  }) async {
    final resolvedName = _validateCategoryName(name);
    final resolvedKind = _validateCategoryKind(kind);
    await _requireUniqueCategoryName(resolvedName);
    final now = _clock();
    final newId = id ?? _uuid.v4();
    return _runWrite(
      () => _categories.transaction(() async {
        await _categories.insertCategory(
          FinanceCategoriesCompanion.insert(
            id: newId,
            name: resolvedName,
            kind: resolvedKind,
            createdAt: now,
            updatedAt: now,
          ),
        );
        final created = await _categories.findById(newId);
        if (created == null) {
          throw StateError('Failed to read back category $newId');
        }
        return created;
      }),
    );
  }

  /// Returns the active category, or null when it is missing or deleted.
  Future<FinanceCategory?> getCategory(String id) async {
    final category = await _categories.findById(id);
    return category == null || category.deletedAt != null ? null : category;
  }

  /// Renames the active category and returns the stored row.
  ///
  /// Throws [FinanceException] when the category is missing, deleted or the
  /// new name is invalid.
  Future<FinanceCategory> renameCategory(String id, String name) async {
    final resolvedName = _validateCategoryName(name);
    await _requireActiveCategory(id);
    await _requireUniqueCategoryName(resolvedName, exceptId: id);
    final now = _clock();
    return _runWrite(
      () => _categories.transaction(() async {
        final rows = await _categories.updateCategory(
          id,
          FinanceCategoriesCompanion(
            name: Value(resolvedName),
            updatedAt: Value(now),
          ),
        );
        if (rows != 1) {
          throw const FinanceException(
            FinanceErrorCode.categoryNotFound,
            'The category was not found',
          );
        }
        final updated = await _categories.findById(id);
        if (updated == null) {
          throw StateError('Failed to read back category $id');
        }
        return updated;
      }),
    );
  }

  /// Soft-deletes the active category and its active budget.
  ///
  /// Its transactions stay intact and are treated as uncategorized by
  /// summaries while the category is deleted. The budget is deleted with it in
  /// the same database transaction, so no orphaned budget remains in summaries
  /// or the UI.
  Future<void> deleteCategory(String id) async {
    await _requireActiveCategory(id);
    final now = _clock();
    await _runWrite(
      () => _categories.transaction(() async {
        final rows = await _categories.softDeleteCategory(id, deletedAt: now);
        if (rows != 1) {
          throw const FinanceException(
            FinanceErrorCode.categoryNotFound,
            'The category was not found',
          );
        }
        final budget = await _budgets.findActiveBudgetForCategory(id);
        if (budget != null) {
          await _budgets.softDeleteBudget(budget.id, deletedAt: now);
        }
      }),
    );
  }

  /// Restores the soft-deleted category.
  Future<void> restoreCategory(String id) async {
    final category = await _categories.findById(id);
    if (category == null || category.deletedAt == null) {
      throw const FinanceException(
        FinanceErrorCode.categoryNotFound,
        'The category was not found',
      );
    }
    final rows = await _runWrite(
      () => _categories.restoreCategory(id, updatedAt: _clock()),
    );
    if (rows != 1) {
      throw const FinanceException(
        FinanceErrorCode.categoryNotFound,
        'The category was not found',
      );
    }
  }

  /// Erases a soft-deleted category for good, with its deleted budgets.
  Future<void> eraseCategory(String id) async {
    await _runWrite(
      () => _categories.transaction(() async {
        await _budgets.permanentlyDeleteBudgetsOf(id);
        if (await _categories.permanentlyDeleteCategory(id) != 1) {
          throw const FinanceException(
            FinanceErrorCode.categoryNotFound,
            'The category was not found',
          );
        }
      }),
    );
  }

  /// Rejects a name that another active category already uses.
  ///
  /// Comparison is trimmed and case-insensitive. The check is best-effort
  /// against a concurrent write; the app serializes finance changes, and no
  /// unique index on names exists.
  Future<void> _requireUniqueCategoryName(
    String name, {
    String? exceptId,
  }) async {
    final wanted = name.toLowerCase();
    final active = await _categories.getActiveCategories();
    final duplicate = active.any(
      (category) =>
          category.id != exceptId &&
          category.name.trim().toLowerCase() == wanted,
    );
    if (duplicate) {
      throw const FinanceException(
        FinanceErrorCode.invalidCategoryName,
        'A category with this name already exists',
      );
    }
  }

  /// Lists active categories in name order.
  Future<List<FinanceCategory>> listActiveCategories({int? limit}) async {
    _validateLimit(limit);
    return _categories.getActiveCategories(limit: limit);
  }
}
