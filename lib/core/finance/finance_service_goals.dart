part of 'finance_service.dart';

/// Savings goal operations of [FinanceService].
mixin _GoalOperations on _FinanceCore {
  /// Creates a goal of [targetMinor], optionally to reach by [targetDate].
  Future<FinanceGoal> createGoal({
    String? id,
    required String name,
    required int targetMinor,
    required String currency,
    int savedMinor = 0,
    DateTime? targetDate,
  }) async {
    final resolvedName = _validateName(name);
    _validatePositiveAmount(targetMinor);
    _validateSaved(savedMinor);
    _validateCurrency(currency);
    final now = _clock();
    final newId = id ?? _uuid.v4();
    return _runWrite(
      () => _goals.transaction(() async {
        await _goals.insertGoal(
          FinanceGoalsCompanion.insert(
            id: newId,
            name: resolvedName,
            targetMinor: targetMinor,
            savedMinor: Value(savedMinor),
            currency: currency,
            targetDate: Value(
              targetDate == null ? null : _normalizeDate(targetDate),
            ),
            createdAt: now,
            updatedAt: now,
          ),
        );
        return _requireActiveGoal(newId);
      }),
    );
  }

  /// Returns the active goal, or null when it is missing or deleted.
  Future<FinanceGoal?> getGoal(String id) async {
    final goal = await _goals.findById(id);
    return goal == null || goal.deletedAt != null ? null : goal;
  }

  /// Lists active goals, oldest first.
  Future<List<FinanceGoal>> listActiveGoals() => _goals.getActiveGoals();

  /// Finds active goals by the words someone used, or by id.
  Future<WordMatches<FinanceGoal>> findGoals(String words) async {
    final byId = await getGoal(words.trim());
    if (byId != null) return (items: [byId], isCertain: true);
    return WordMatcher.find(
      await listActiveGoals(),
      words,
      textOf: (goal) => goal.name,
      today: _clock().toLocal(),
      kindWords: const {'goal', 'goals', 'savings', 'saving', 'fund'},
    );
  }

  /// Updates the active goal and returns the stored row.
  ///
  /// A null argument leaves that field unchanged. The currency is fixed,
  /// because the saved amount would otherwise mean something else.
  Future<FinanceGoal> updateGoal(
    String id, {
    String? name,
    int? targetMinor,
    int? savedMinor,
    DateTime? targetDate,
    bool clearTargetDate = false,
  }) async {
    if (clearTargetDate && targetDate != null) {
      throw const FinanceException(
        FinanceErrorCode.conflictingArguments,
        'Cannot set and clear the target date at once',
      );
    }
    await _requireActiveGoal(id);
    final resolvedName = name == null ? null : _validateName(name);
    if (targetMinor != null) _validatePositiveAmount(targetMinor);
    if (savedMinor != null) _validateSaved(savedMinor);
    return _runWrite(
      () => _goals.transaction(() async {
        await _goals.updateGoal(
          id,
          FinanceGoalsCompanion(
            name: Value.absentIfNull(resolvedName),
            targetMinor: Value.absentIfNull(targetMinor),
            savedMinor: Value.absentIfNull(savedMinor),
            targetDate: clearTargetDate
                ? const Value(null)
                : Value.absentIfNull(
                    targetDate == null ? null : _normalizeDate(targetDate),
                  ),
            updatedAt: Value(_clock()),
          ),
        );
        return _requireActiveGoal(id);
      }),
    );
  }

  /// Adds [amountMinor] to what is saved, or takes it out when negative.
  ///
  /// More than is saved cannot be taken out. This is not a transaction, so
  /// income and expenses stay the same.
  Future<FinanceGoal> addToGoal(String id, int amountMinor) => _runWrite(
    () => _goals.transaction(() async {
      final goal = await _requireActiveGoal(id);
      if (amountMinor == 0 ||
          amountMinor.abs() > FinanceService.maxAmountMinor) {
        throw const FinanceException(
          FinanceErrorCode.invalidAmount,
          'Amount must be a whole number of minor units other than zero',
        );
      }
      return updateGoal(id, savedMinor: goal.savedMinor + amountMinor);
    }),
  );

  /// Soft-deletes the active goal.
  Future<void> deleteGoal(String id) async {
    await _requireActiveGoal(id);
    await _runWrite(() => _goals.softDeleteGoal(id, deletedAt: _clock()));
  }

  /// Restores a soft-deleted goal.
  Future<void> restoreGoal(String id) => _runWrite(() async {
    if (await _goals.restoreGoal(id, updatedAt: _clock()) != 1) {
      throw _goalNotFound;
    }
  });

  /// Erases a soft-deleted goal for good.
  Future<void> eraseGoal(String id) => _runWrite(() async {
    if (await _goals.permanentlyDeleteGoal(id) != 1) throw _goalNotFound;
  });

  void _validateSaved(int savedMinor) {
    if (savedMinor < 0) {
      throw const FinanceException(
        FinanceErrorCode.invalidAmount,
        'The saved amount cannot be below zero',
      );
    }
    _validateAmountCeiling(savedMinor);
  }

  Future<FinanceGoal> _requireActiveGoal(String id) async =>
      await getGoal(id) ?? (throw _goalNotFound);

  static const _goalNotFound = FinanceException(
    FinanceErrorCode.goalNotFound,
    'The goal was not found',
  );
}
