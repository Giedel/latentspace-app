part of 'finance_service.dart';

/// What paying a bill changed, so it can be undone.
class BillPayment {
  const BillPayment({
    required this.bill,
    required this.transaction,
    required this.dueOn,
  });

  /// The bill with its next due date.
  final FinanceBill bill;

  /// The expense that was added.
  final FinanceTransaction transaction;

  /// The due date that was paid.
  final DateTime dueOn;
}

/// Recurring bill operations of [FinanceService].
mixin _BillOperations on _FinanceCore, _TransactionOperations {
  /// Creates a bill that is first due on the date of [dueOn].
  Future<FinanceBill> createBill({
    String? id,
    required String name,
    required int amountMinor,
    required String currency,
    required BillFrequency frequency,
    required DateTime dueOn,
    String? categoryId,
    bool showOnCalendar = true,
  }) async {
    final resolvedName = _validateName(name);
    _validatePositiveAmount(amountMinor);
    _validateCurrency(currency);
    if (categoryId != null) await _requireActiveCategory(categoryId);
    final due = _normalizeDate(dueOn);
    final now = _clock();
    final newId = id ?? _uuid.v4();
    return _runWrite(
      () => _bills.transaction(() async {
        await _bills.insertBill(
          FinanceBillsCompanion.insert(
            id: newId,
            name: resolvedName,
            amountMinor: amountMinor,
            currency: currency,
            categoryId: Value(categoryId),
            frequency: frequency.name,
            firstDueOn: due,
            nextDueOn: due,
            showOnCalendar: Value(showOnCalendar),
            createdAt: now,
            updatedAt: now,
          ),
        );
        return _requireActiveBill(newId);
      }),
    );
  }

  /// Returns the active bill, or null when it is missing or deleted.
  Future<FinanceBill?> getBill(String id) async {
    final bill = await _bills.findById(id);
    return bill == null || bill.deletedAt != null ? null : bill;
  }

  /// Lists active bills, soonest due first.
  Future<List<FinanceBill>> listActiveBills() => _bills.getActiveBills();

  /// Finds active bills by the words someone used, or by id.
  Future<WordMatches<FinanceBill>> findBills(String words) async {
    final byId = await getBill(words.trim());
    if (byId != null) return (items: [byId], isCertain: true);
    return WordMatcher.find(
      await listActiveBills(),
      words,
      textOf: (bill) => bill.name,
      dayOf: (bill) => bill.nextDueOn,
      today: _clock().toLocal(),
      kindWords: const {'bill', 'bills', 'payment', 'pay', 'paid'},
    );
  }

  /// Updates the active bill and returns the stored row.
  ///
  /// A null argument leaves that field unchanged. A new [dueOn] or [frequency]
  /// starts the pattern again from the next due date.
  Future<FinanceBill> updateBill(
    String id, {
    String? name,
    int? amountMinor,
    String? currency,
    BillFrequency? frequency,
    DateTime? dueOn,
    String? categoryId,
    bool clearCategory = false,
    bool? showOnCalendar,
  }) async {
    if (clearCategory && categoryId != null) {
      throw const FinanceException(
        FinanceErrorCode.conflictingArguments,
        'Cannot set and clear the category at once',
      );
    }
    final bill = await _requireActiveBill(id);
    final resolvedName = name == null ? null : _validateName(name);
    if (amountMinor != null) _validatePositiveAmount(amountMinor);
    if (currency != null) _validateCurrency(currency);
    if (categoryId != null) await _requireActiveCategory(categoryId);
    final due = dueOn == null ? bill.nextDueOn : _normalizeDate(dueOn);
    final restarts =
        due != bill.nextDueOn ||
        (frequency != null && frequency.name != bill.frequency);
    return _runWrite(
      () => _bills.transaction(() async {
        await _bills.updateBill(
          id,
          FinanceBillsCompanion(
            name: Value.absentIfNull(resolvedName),
            amountMinor: Value.absentIfNull(amountMinor),
            currency: Value.absentIfNull(currency),
            frequency: Value.absentIfNull(frequency?.name),
            firstDueOn: restarts ? Value(due) : const Value.absent(),
            nextDueOn: Value(due),
            categoryId: clearCategory
                ? const Value(null)
                : Value.absentIfNull(categoryId),
            showOnCalendar: Value.absentIfNull(showOnCalendar),
            updatedAt: Value(_clock()),
          ),
        );
        return _requireActiveBill(id);
      }),
    );
  }

  /// Pays the bill once: adds its expense and moves the due date on.
  ///
  /// The expense is dated [paidOn], or today. Both changes succeed or fail
  /// together. With [expectedDueOn] the payment is refused when that date was
  /// already paid, so a second tap cannot pay twice. [transactionId] becomes the
  /// id of the expense.
  Future<BillPayment> payBill(
    String id, {
    String? transactionId,
    DateTime? paidOn,
    DateTime? expectedDueOn,
  }) => _runWrite(
    () => _bills.transaction(() async {
      final bill = await _requireActiveBill(id);
      if (expectedDueOn != null && bill.nextDueOn != expectedDueOn) {
        throw const FinanceException(
          FinanceErrorCode.billAlreadyPaid,
          'This payment was already recorded',
        );
      }
      final categoryId = bill.categoryId;
      final category = categoryId == null
          ? null
          : await _categories.findById(categoryId);
      final transaction = await createTransaction(
        id: transactionId,
        kind: 'expense',
        amountMinor: bill.amountMinor,
        currency: bill.currency,
        // A deleted category must not stop a payment.
        categoryId: category?.deletedAt == null ? category?.id : null,
        note: bill.name,
        occurredAt: paidOn ?? _clock().toLocal(),
      );
      await _bills.updateBill(
        id,
        FinanceBillsCompanion(
          nextDueOn: Value(_scheduleOf(bill).after(bill.nextDueOn)),
          updatedAt: Value(_clock()),
        ),
      );
      return BillPayment(
        bill: await _requireActiveBill(id),
        transaction: transaction,
        dueOn: bill.nextDueOn,
      );
    }),
  );

  /// Takes [payment] back: deletes its expense and makes the date due again.
  ///
  /// Refused with [FinanceErrorCode.conflictingArguments] when the bill's due
  /// date changed since, because it would then be wrong.
  Future<void> undoBillPayment(BillPayment payment) => _runWrite(
    () => _bills.transaction(() async {
      final bill = await _requireActiveBill(payment.bill.id);
      if (bill.nextDueOn != payment.bill.nextDueOn) {
        throw const FinanceException(
          FinanceErrorCode.conflictingArguments,
          'The bill changed since this payment',
        );
      }
      await deleteTransaction(payment.transaction.id);
      await _bills.updateBill(
        bill.id,
        FinanceBillsCompanion(
          nextDueOn: Value(payment.dueOn),
          updatedAt: Value(_clock()),
        ),
      );
    }),
  );

  /// The unpaid due dates of [bill] from [from] up to and not including [to].
  List<DateTime> billDueDates(FinanceBill bill, DateTime from, DateTime to) {
    final start = _normalizeDate(from);
    return _scheduleOf(bill).between(
      start.isBefore(bill.nextDueOn) ? bill.nextDueOn : start,
      _normalizeDate(to),
    );
  }

  /// Soft-deletes the active bill. Payments already made stay.
  Future<void> deleteBill(String id) async {
    await _requireActiveBill(id);
    await _runWrite(() => _bills.softDeleteBill(id, deletedAt: _clock()));
  }

  /// Restores a soft-deleted bill.
  Future<void> restoreBill(String id) => _runWrite(() async {
    if (await _bills.restoreBill(id, updatedAt: _clock()) != 1) {
      throw _billNotFound;
    }
  });

  /// Erases a soft-deleted bill for good.
  Future<void> eraseBill(String id) => _runWrite(() async {
    if (await _bills.permanentlyDeleteBill(id) != 1) throw _billNotFound;
  });

  BillSchedule _scheduleOf(FinanceBill bill) => BillSchedule(
    first: bill.firstDueOn,
    frequency: BillFrequency.tryParse(bill.frequency)!,
  );

  Future<FinanceBill> _requireActiveBill(String id) async =>
      await getBill(id) ?? (throw _billNotFound);

  static const _billNotFound = FinanceException(
    FinanceErrorCode.billNotFound,
    'The bill was not found',
  );
}
