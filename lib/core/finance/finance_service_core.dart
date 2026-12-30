part of 'finance_service.dart';

/// Shared state and validation for the [FinanceService] operations.
mixin _FinanceCore {
  FinanceCategoryDao get _categories;
  FinanceTransactionDao get _transactions;
  FinanceBudgetDao get _budgets;
  FinanceBillDao get _bills;
  FinanceGoalDao get _goals;
  Uuid get _uuid;
  DateTime Function() get _clock;

  String _validateCategoryName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty ||
        trimmed.length > FinanceService.maxCategoryNameLength) {
      throw FinanceException(
        FinanceErrorCode.invalidCategoryName,
        'Category name must contain 1-${FinanceService.maxCategoryNameLength} characters',
      );
    }
    return trimmed;
  }

  /// Validates the name of a bill or goal and returns it trimmed.
  String _validateName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > FinanceService.maxNameLength) {
      throw const FinanceException(
        FinanceErrorCode.invalidName,
        'Name must contain 1-${FinanceService.maxNameLength} characters',
      );
    }
    return trimmed;
  }

  String _validateCategoryKind(String kind) {
    if (kind != 'expense' && kind != 'income') {
      throw const FinanceException(
        FinanceErrorCode.invalidCategoryKind,
        'Category kind must be expense or income',
      );
    }
    return kind;
  }

  String _validateTransactionKind(String kind) {
    if (kind != 'expense' && kind != 'income') {
      throw const FinanceException(
        FinanceErrorCode.invalidTransactionKind,
        'Transaction kind must be expense or income',
      );
    }
    return kind;
  }

  int _validatePositiveAmount(int amountMinor) {
    if (amountMinor <= 0) {
      throw const FinanceException(
        FinanceErrorCode.invalidAmount,
        'Amount must be a positive whole number of minor units',
      );
    }
    return _validateAmountCeiling(amountMinor);
  }

  int _validateBudgetAmount(int amountMinor) {
    if (amountMinor < 0) {
      throw const FinanceException(
        FinanceErrorCode.invalidAmount,
        'Budget limit must be zero or a positive whole number of minor units',
      );
    }
    return _validateAmountCeiling(amountMinor);
  }

  /// Rejects an amount above [FinanceService.maxAmountMinor].
  ///
  /// The ceiling keeps money arithmetic far from 64-bit overflow; the message
  /// carries no amount.
  int _validateAmountCeiling(int amountMinor) {
    if (amountMinor > FinanceService.maxAmountMinor) {
      throw const FinanceException(
        FinanceErrorCode.invalidAmount,
        'Amount is above the supported maximum',
      );
    }
    return amountMinor;
  }

  /// Validates a transaction note and returns it unchanged.
  String _validateNote(String note) {
    if (note.length > FinanceService.maxNoteLength) {
      throw FinanceException(
        FinanceErrorCode.invalidNote,
        'Note must be at most ${FinanceService.maxNoteLength} characters',
      );
    }
    return note;
  }

  String _validateCurrency(String currency) {
    if (!Money.isWellFormedCurrency(currency)) {
      throw const FinanceException(
        FinanceErrorCode.invalidCurrency,
        'Currency must be a three-letter ISO 4217 code',
      );
    }
    return currency;
  }

  void _validateLimit(int? limit) {
    if (limit == null) return;
    if (limit <= 0 || limit > FinanceService.maxLimit) {
      throw FinanceException(
        FinanceErrorCode.invalidLimit,
        'Limit must be between 1 and ${FinanceService.maxLimit}',
      );
    }
  }

  /// The calendar date of [value] at UTC midnight.
  ///
  /// Finance dates are calendar dates, not instants: the year, month and day
  /// fields of [value] are kept and the time of day is dropped.
  DateTime _normalizeDate(DateTime value) =>
      DateTime.utc(value.year, value.month, value.day);

  /// The half-open range of [month]: first instant inclusive, next month
  /// exclusive.
  (DateTime, DateTime) _monthRange(DateTime month) => (
    DateTime.utc(month.year, month.month, 1),
    DateTime.utc(month.year, month.month + 1, 1),
  );

  Future<FinanceCategory> _requireActiveCategory(String id) async {
    final category = await _categories.findById(id);
    if (category == null || category.deletedAt != null) {
      throw const FinanceException(
        FinanceErrorCode.categoryNotFound,
        'The category was not found',
      );
    }
    return category;
  }

  Future<FinanceTransaction> _requireActiveTransaction(String id) async {
    final transaction = await _transactions.findById(id);
    if (transaction == null || transaction.deletedAt != null) {
      throw const FinanceException(
        FinanceErrorCode.transactionNotFound,
        'The transaction was not found',
      );
    }
    return transaction;
  }

  Future<FinanceBudget> _requireActiveBudget(String id) async {
    final budget = await _budgets.findById(id);
    if (budget == null || budget.deletedAt != null) {
      throw const FinanceException(
        FinanceErrorCode.budgetNotFound,
        'The budget was not found',
      );
    }
    return budget;
  }

  /// Runs a write and converts raw database errors into [FinanceException].
  ///
  /// [onSqlite] maps a database error to a more specific domain error; without
  /// it any database error becomes a generic storage failure.
  Future<T> _runWrite<T>(
    Future<T> Function() action, {
    FinanceException Function(SqliteException error)? onSqlite,
  }) async {
    try {
      return await action();
    } on SqliteException catch (error) {
      if (onSqlite != null) throw onSqlite(error);
      throw const FinanceException(
        FinanceErrorCode.storageFailure,
        'The finance record could not be saved',
      );
    }
  }

  /// Maps a budget write error: the partial unique index means a conflict.
  FinanceException _budgetWriteError(SqliteException error) {
    if (error.extendedResultCode == 2067) {
      return const FinanceException(
        FinanceErrorCode.budgetAlreadyExists,
        'An active budget already exists for this category',
      );
    }
    return const FinanceException(
      FinanceErrorCode.storageFailure,
      'The budget could not be saved',
    );
  }
}
