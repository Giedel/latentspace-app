part of 'finance_service.dart';

/// Category operations of [FinanceService].
mixin _CategoryOperations on _FinanceCore {
  /// Creates a validated category and returns the stored row.
  Future<FinanceCategory> createCategory({
    required String name,
    required String kind,
  }) async {
    final resolvedName = _validateCategoryName(name);
    final resolvedKind = _validateCategoryKind(kind);
    final now = _clock();
    final id = _uuid.v4();
    return _runWrite(
      () => _categories.transaction(() async {
        await _categories.insertCategory(
          FinanceCategoriesCompanion.insert(
            id: id,
            name: resolvedName,
            kind: resolvedKind,
            createdAt: now,
            updatedAt: now,
          ),
        );
        final created = await _categories.findById(id);
        if (created == null) {
          throw StateError('Failed to read back category $id');
        }
        return created;
      }),
    );
  }

  /// Renames the active category and returns the stored row.
  ///
  /// Throws [FinanceException] when the category is missing, deleted or the
  /// new name is invalid.
  Future<FinanceCategory> renameCategory(String id, String name) async {
    final resolvedName = _validateCategoryName(name);
    await _requireActiveCategory(id);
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

  /// Soft-deletes the active category.
  ///
  /// Its transactions stay intact and are treated as uncategorized by
  /// summaries while the category is deleted.
  Future<void> deleteCategory(String id) async {
    await _requireActiveCategory(id);
    await _runWrite(() async {
      final rows = await _categories.softDeleteCategory(
        id,
        deletedAt: _clock(),
      );
      if (rows != 1) {
        throw const FinanceException(
          FinanceErrorCode.categoryNotFound,
          'The category was not found',
        );
      }
    });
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

  /// Lists active categories in name order.
  Future<List<FinanceCategory>> listActiveCategories({int? limit}) async {
    _validateLimit(limit);
    return _categories.getActiveCategories(limit: limit);
  }
}
