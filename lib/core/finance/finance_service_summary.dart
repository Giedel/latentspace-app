part of 'finance_service.dart';

/// Summary operations of [FinanceService].
mixin _SummaryOperations on _FinanceCore {
  /// The verified figures of [month], computed from stored rows.
  ///
  /// Uses the half-open month range, so the first day belongs to the month and
  /// the first day of the next month does not.
  Future<FinanceSummary> getMonthSummary(DateTime month) async {
    final (from, to) = _monthRange(month);
    final transactions = await _transactions.getTransactionsInRange(from, to);
    final categories = await _categories.getActiveCategories();
    final budgets = await _budgets.getActiveBudgets();
    return FinanceSummary.calculate(
      from: from,
      to: to,
      transactions: transactions,
      categories: categories,
      budgets: budgets,
    );
  }

  /// What the figures of [month] mean: shares, recent months, the change
  /// against the month before and what is safe to spend.
  Future<FinanceInsights> getInsights(DateTime month) async {
    final (_, to) = _monthRange(month);
    return FinanceInsights.calculate(
      month: month,
      today: _clock().toLocal(),
      transactions: await _transactions.getTransactionsInRange(
        FinanceInsights.firstMonth(month),
        to,
      ),
      categories: await _categories.getActiveCategories(),
      budgets: await _budgets.getActiveBudgets(),
    );
  }

  /// Progress of every active budget in [month].
  Future<List<BudgetProgress>> listBudgetProgressForMonth(
    DateTime month,
  ) async {
    final summary = await getMonthSummary(month);
    return summary.budgetProgress;
  }
}
