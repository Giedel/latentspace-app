part of 'finance_service.dart';

/// Budget operations of [FinanceService].
mixin _BudgetOperations on _FinanceCore {
  /// Creates the category's monthly budget and returns the stored row.
  ///
  /// The database allows one active budget per category; a second one fails
  /// with [FinanceErrorCode.budgetAlreadyExists].
  Future<FinanceBudget> createBudget({
    String? id,
    required String categoryId,
    required int amountMinor,
    required String currency,
  }) async {
    await _requireActiveCategory(categoryId);
    _validateBudgetAmount(amountMinor);
    _validateCurrency(currency);
    final now = _clock();
    final newId = id ?? _uuid.v4();
    return _runWrite(
      () => _budgets.transaction(() async {
        final existing = await _budgets.findActiveBudgetForCategory(categoryId);
        if (existing != null) {
          throw const FinanceException(
            FinanceErrorCode.budgetAlreadyExists,
            'An active budget already exists for this category',
          );
        }
        await _budgets.insertBudget(
          FinanceBudgetsCompanion.insert(
            id: newId,
            categoryId: categoryId,
            amountMinor: amountMinor,
            currency: currency,
            createdAt: now,
            updatedAt: now,
          ),
        );
        final created = await _budgets.findById(newId);
        if (created == null) {
          throw StateError('Failed to read back budget $newId');
        }
        return created;
      }),
      onSqlite: _budgetWriteError,
    );
  }

  /// Returns the active budget, or null when it is missing or deleted.
  Future<FinanceBudget?> getBudget(String id) async {
    final budget = await _budgets.findById(id);
    return budget == null || budget.deletedAt != null ? null : budget;
  }

  /// Updates the active budget's limit or currency and returns the stored row.
  Future<FinanceBudget> updateBudget(
    String id, {
    int? amountMinor,
    String? currency,
  }) async {
    await _requireActiveBudget(id);
    if (amountMinor != null) _validateBudgetAmount(amountMinor);
    if (currency != null) _validateCurrency(currency);
    final now = _clock();
    return _runWrite(
      () => _budgets.transaction(() async {
        final rows = await _budgets.updateBudget(
          id,
          FinanceBudgetsCompanion(
            amountMinor: amountMinor == null
                ? const Value.absent()
                : Value(amountMinor),
            currency: currency == null ? const Value.absent() : Value(currency),
            updatedAt: Value(now),
          ),
        );
        if (rows != 1) {
          throw const FinanceException(
            FinanceErrorCode.budgetNotFound,
            'The budget was not found',
          );
        }
        final updated = await _budgets.findById(id);
        if (updated == null) {
          throw StateError('Failed to read back budget $id');
        }
        return updated;
      }),
      onSqlite: _budgetWriteError,
    );
  }

  /// Soft-deletes the active budget, freeing its category.
  Future<void> deleteBudget(String id) async {
    await _requireActiveBudget(id);
    await _runWrite(() async {
      final rows = await _budgets.softDeleteBudget(id, deletedAt: _clock());
      if (rows != 1) {
        throw const FinanceException(
          FinanceErrorCode.budgetNotFound,
          'The budget was not found',
        );
      }
    });
  }

  /// Restores the soft-deleted budget.
  ///
  /// Throws [FinanceErrorCode.budgetAlreadyExists] when another active budget
  /// already occupies the category; the database's partial unique index is
  /// reported as that typed error, never as a raw database exception.
  Future<void> restoreBudget(String id) async {
    final budget = await _budgets.findById(id);
    if (budget == null || budget.deletedAt == null) {
      throw const FinanceException(
        FinanceErrorCode.budgetNotFound,
        'The budget was not found',
      );
    }
    await _runWrite(() async {
      final rows = await _budgets.restoreBudget(id, updatedAt: _clock());
      if (rows != 1) {
        throw const FinanceException(
          FinanceErrorCode.budgetNotFound,
          'The budget was not found',
        );
      }
    }, onSqlite: _budgetWriteError);
  }

  /// Erases a soft-deleted budget for good.
  Future<void> eraseBudget(String id) async {
    await _runWrite(
      () => _budgets.transaction(() async {
        if (await _budgets.permanentlyDeleteBudget(id) != 1) {
          throw const FinanceException(
            FinanceErrorCode.budgetNotFound,
            'The budget was not found',
          );
        }
      }),
    );
  }

  /// Lists active budgets newest first.
  Future<List<FinanceBudget>> listActiveBudgets({int? limit}) async {
    _validateLimit(limit);
    return _budgets.getActiveBudgets(limit: limit);
  }
}
