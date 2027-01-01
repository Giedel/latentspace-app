part of 'finance_service.dart';

/// Transaction operations of [FinanceService].
mixin _TransactionOperations on _FinanceCore {
  /// Creates a validated transaction and returns the stored row.
  ///
  /// [occurredAt] is stored as UTC midnight of its calendar date. A
  /// [categoryId] must name an active category; omitting it leaves the
  /// transaction uncategorized.
  Future<FinanceTransaction> createTransaction({
    String? id,
    required String kind,
    required int amountMinor,
    required String currency,
    String? categoryId,
    String note = '',
    required DateTime occurredAt,
  }) async {
    final resolvedKind = _validateTransactionKind(kind);
    _validatePositiveAmount(amountMinor);
    _validateCurrency(currency);
    final resolvedNote = _validateNote(note);
    if (categoryId != null) await _requireActiveCategory(categoryId);
    final occurred = _normalizeDate(occurredAt);
    final now = _clock();
    final newId = id ?? _uuid.v4();
    return _runWrite(
      () => _transactions.transaction(() async {
        await _transactions.insertTransaction(
          FinanceTransactionsCompanion.insert(
            id: newId,
            kind: resolvedKind,
            amountMinor: amountMinor,
            currency: currency,
            categoryId: categoryId == null
                ? const Value.absent()
                : Value(categoryId),
            note: resolvedNote.isEmpty
                ? const Value.absent()
                : Value(resolvedNote),
            occurredAt: occurred,
            createdAt: now,
            updatedAt: now,
          ),
        );
        final created = await _transactions.findById(newId);
        if (created == null) {
          throw StateError('Failed to read back transaction $newId');
        }
        return created;
      }),
    );
  }

  /// Returns the active transaction, or null when it is missing or deleted.
  Future<FinanceTransaction?> getTransaction(String id) async {
    final transaction = await _transactions.findById(id);
    if (transaction == null || transaction.deletedAt != null) return null;
    return transaction;
  }

  /// Updates the active transaction and returns the stored row.
  ///
  /// A null argument leaves that field unchanged. Clearing the category needs
  /// [clearCategory]; setting and clearing it in the same call is rejected.
  Future<FinanceTransaction> updateTransaction(
    String id, {
    String? kind,
    int? amountMinor,
    String? currency,
    String? categoryId,
    bool clearCategory = false,
    String? note,
    DateTime? occurredAt,
  }) async {
    if (clearCategory && categoryId != null) {
      throw const FinanceException(
        FinanceErrorCode.conflictingArguments,
        'Cannot set and clear the category at once',
      );
    }
    await _requireActiveTransaction(id);
    final resolvedKind = kind == null ? null : _validateTransactionKind(kind);
    if (amountMinor != null) _validatePositiveAmount(amountMinor);
    if (currency != null) _validateCurrency(currency);
    final resolvedNote = note == null ? null : _validateNote(note);
    if (categoryId != null) await _requireActiveCategory(categoryId);
    final occurred = occurredAt == null ? null : _normalizeDate(occurredAt);
    final now = _clock();
    return _runWrite(
      () => _transactions.transaction(() async {
        final rows = await _transactions.updateTransaction(
          id,
          FinanceTransactionsCompanion(
            kind: resolvedKind == null
                ? const Value.absent()
                : Value(resolvedKind),
            amountMinor: amountMinor == null
                ? const Value.absent()
                : Value(amountMinor),
            currency: currency == null ? const Value.absent() : Value(currency),
            categoryId: clearCategory
                ? const Value(null)
                : categoryId == null
                ? const Value.absent()
                : Value(categoryId),
            note: resolvedNote == null
                ? const Value.absent()
                : Value(resolvedNote),
            occurredAt: occurred == null
                ? const Value.absent()
                : Value(occurred),
            updatedAt: Value(now),
          ),
        );
        if (rows != 1) {
          throw const FinanceException(
            FinanceErrorCode.transactionNotFound,
            'The transaction was not found',
          );
        }
        final updated = await _transactions.findById(id);
        if (updated == null) {
          throw StateError('Failed to read back transaction $id');
        }
        return updated;
      }),
    );
  }

  /// Soft-deletes the active transaction.
  Future<void> deleteTransaction(String id) async {
    await _requireActiveTransaction(id);
    await _runWrite(() async {
      final rows = await _transactions.softDeleteTransaction(
        id,
        deletedAt: _clock(),
      );
      if (rows != 1) {
        throw const FinanceException(
          FinanceErrorCode.transactionNotFound,
          'The transaction was not found',
        );
      }
    });
  }

  /// Restores the soft-deleted transaction.
  Future<void> restoreTransaction(String id) async {
    final transaction = await _transactions.findById(id);
    if (transaction == null || transaction.deletedAt == null) {
      throw const FinanceException(
        FinanceErrorCode.transactionNotFound,
        'The transaction was not found',
      );
    }
    final rows = await _runWrite(
      () => _transactions.restoreTransaction(id, updatedAt: _clock()),
    );
    if (rows != 1) {
      throw const FinanceException(
        FinanceErrorCode.transactionNotFound,
        'The transaction was not found',
      );
    }
  }

  /// Erases a soft-deleted transaction for good.
  Future<void> eraseTransaction(String id) async {
    await _runWrite(
      () => _transactions.transaction(() async {
        if (await _transactions.permanentlyDeleteTransaction(id) != 1) {
          throw const FinanceException(
            FinanceErrorCode.transactionNotFound,
            'The transaction was not found',
          );
        }
      }),
    );
  }

  /// Finds active transactions by the words someone used for them, such as
  /// "zebra snack" or "3 pesos yesterday". An id finds exactly that one.
  Future<WordMatches<FinanceTransaction>> findTransactions(String words) async {
    final byId = await getTransaction(words.trim());
    if (byId != null) return (items: [byId], isCertain: true);
    final categories = {
      for (final category in await _categories.getActiveCategories())
        category.id: category.name,
    };
    return WordMatcher.find(
      await _transactions.getActiveTransactions(),
      words,
      textOf: (item) => '${item.note} ${categories[item.categoryId] ?? ''}',
      dayOf: (item) => item.occurredAt,
      today: _clock(),
      kindWords: _transactionWords,
      alsoFits: (word, item) =>
          switch (Money.parse(word, currency: item.currency)) {
            MoneyParsed(:final money) => money.minorUnits == item.amountMinor,
            _ => false,
          },
    );
  }

  static const _transactionWords = {
    ...{'expense', 'expenses', 'income', 'transaction', 'transactions'},
    ...{'entry', 'payment', 'purchase', 'cost', 'record', 'spent', 'paid'},
    ...{'peso', 'pesos', 'php', 'dollar', 'dollars', 'usd', 'euro', 'euros'},
  };

  /// Lists every active transaction newest first, for an export.
  Future<List<FinanceTransaction>> listAllTransactions() =>
      _transactions.getActiveTransactions();

  /// Lists active transactions newest first.
  ///
  /// Both range bounds or neither: with both, only rows in the half-open range
  /// `[from, to)` are returned. [limit] always bounds the result.
  Future<List<FinanceTransaction>> listTransactions({
    DateTime? from,
    DateTime? to,
    int limit = FinanceService.defaultLimit,
  }) async {
    _validateLimit(limit);
    if ((from == null) != (to == null)) {
      throw const FinanceException(
        FinanceErrorCode.invalidDateRange,
        'Both range bounds are required',
      );
    }
    if (from == null) {
      return _transactions.getActiveTransactions(limit: limit);
    }
    final rangeStart = _normalizeDate(from);
    final rangeEnd = _normalizeDate(to!);
    if (!rangeStart.isBefore(rangeEnd)) {
      throw const FinanceException(
        FinanceErrorCode.invalidDateRange,
        'The range start must be before its end',
      );
    }
    return _transactions.getTransactionsInRange(
      rangeStart,
      rangeEnd,
      limit: limit,
    );
  }
}
