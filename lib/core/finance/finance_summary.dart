import '../database/app_database.dart';

/// One currency's income, expense and net for a period.
class CurrencySummary {
  const CurrencySummary({
    required this.currency,
    required this.incomeMinor,
    required this.expenseMinor,
  });

  final String currency;
  final int incomeMinor;
  final int expenseMinor;

  /// Income minus expense, in [currency]'s minor units.
  int get netMinor => incomeMinor - expenseMinor;
}

/// One category's income and expense for a period, in one currency.
///
/// [categoryId] is null for uncategorized transactions. [categoryName] is null
/// when the transaction has no category or its category is not active.
class CategorySummary {
  const CategorySummary({
    required this.categoryId,
    required this.categoryName,
    required this.currency,
    required this.incomeMinor,
    required this.expenseMinor,
  });

  final String? categoryId;
  final String? categoryName;
  final String currency;
  final int incomeMinor;
  final int expenseMinor;

  /// Income minus expense, in [currency]'s minor units.
  int get netMinor => incomeMinor - expenseMinor;
}

/// Progress of one active budget for a period.
class BudgetProgress {
  const BudgetProgress({
    required this.budgetId,
    required this.categoryId,
    required this.categoryName,
    required this.currency,
    required this.limitMinor,
    required this.spentMinor,
  });

  final String budgetId;
  final String categoryId;
  final String? categoryName;
  final String currency;
  final int limitMinor;
  final int spentMinor;

  /// The limit minus what was spent; negative when over budget.
  int get remainingMinor => limitMinor - spentMinor;

  /// Spent as a whole percentage of the limit.
  ///
  /// Null when the limit is zero: no percentage exists, and [isOverBudget]
  /// still reports spending against a zero limit. The calculation cannot
  /// overflow, because the wide multiplication is done in [BigInt].
  int? get percent {
    if (limitMinor <= 0) return null;
    final value =
        (BigInt.from(spentMinor) * BigInt.from(100)) ~/ BigInt.from(limitMinor);
    return value.isValidInt ? value.toInt() : _maxInt;
  }

  /// Whether spending is strictly above the limit.
  bool get isOverBudget => spentMinor > limitMinor;
}

/// Verified figures for one stored period.
///
/// Every number is derived from the given stored rows: nothing is invented and
/// no currency is converted into another. Rows outside `[from, to)`, and
/// soft-deleted rows, are ignored.
class FinanceSummary {
  const FinanceSummary._({
    required this.from,
    required this.to,
    required this.currencyTotals,
    required this.categoryTotals,
    required this.budgetProgress,
    required this.hasUncategorizedSpending,
    required this.hasMultipleCurrencies,
  });

  /// The first instant of the period (inclusive).
  final DateTime from;

  /// The end of the period (exclusive).
  final DateTime to;

  /// Income, expense and net per currency, sorted by currency.
  final List<CurrencySummary> currencyTotals;

  /// Income and expense per category and currency, in a stable order.
  final List<CategorySummary> categoryTotals;

  /// Progress of every active budget, in a stable order.
  final List<BudgetProgress> budgetProgress;

  /// Whether an expense has no active category, so totals are incomplete.
  final bool hasUncategorizedSpending;

  /// Whether more than one currency is present, so no single total exists.
  final bool hasMultipleCurrencies;

  /// The totals for [currency], or null when it has no rows.
  CurrencySummary? totalsFor(String currency) {
    for (final total in currencyTotals) {
      if (total.currency == currency) return total;
    }
    return null;
  }

  /// Calculates the summary of `[from, to)` from stored rows.
  ///
  /// Throws [ArgumentError] when [from] is not before [to].
  factory FinanceSummary.calculate({
    required DateTime from,
    required DateTime to,
    required Iterable<FinanceTransaction> transactions,
    required Iterable<FinanceCategory> categories,
    required Iterable<FinanceBudget> budgets,
  }) {
    if (!from.isBefore(to)) {
      throw ArgumentError.value(to, 'to', 'must be after from');
    }

    final categoryNames = <String, String>{
      for (final category in categories)
        if (category.deletedAt == null) category.id: category.name,
    };
    final activeBudgets = [
      for (final budget in budgets)
        if (budget.deletedAt == null) budget,
    ];
    final rows = [
      for (final transaction in transactions)
        if (transaction.deletedAt == null &&
            !transaction.occurredAt.isBefore(from) &&
            transaction.occurredAt.isBefore(to))
          transaction,
    ];

    final totals = <String, _MutableTotals>{};
    final perCategory = <(String?, String), _MutableTotals>{};
    final currencies = <String>{};
    var hasUncategorizedSpending = false;

    for (final row in rows) {
      currencies.add(row.currency);
      final total = totals.putIfAbsent(row.currency, _MutableTotals.new);
      final category = perCategory.putIfAbsent((
        row.categoryId,
        row.currency,
      ), _MutableTotals.new);
      if (row.kind == 'income') {
        total.incomeMinor = _saturatingAdd(total.incomeMinor, row.amountMinor);
        category.incomeMinor = _saturatingAdd(
          category.incomeMinor,
          row.amountMinor,
        );
      } else if (row.kind == 'expense') {
        total.expenseMinor = _saturatingAdd(
          total.expenseMinor,
          row.amountMinor,
        );
        category.expenseMinor = _saturatingAdd(
          category.expenseMinor,
          row.amountMinor,
        );
        if (row.categoryId == null ||
            !categoryNames.containsKey(row.categoryId)) {
          hasUncategorizedSpending = true;
        }
      }
    }
    for (final budget in activeBudgets) {
      currencies.add(budget.currency);
    }

    final currencyTotals = [
      for (final entry in totals.entries)
        CurrencySummary(
          currency: entry.key,
          incomeMinor: entry.value.incomeMinor,
          expenseMinor: entry.value.expenseMinor,
        ),
    ]..sort((a, b) => a.currency.compareTo(b.currency));

    final categoryTotals = [
      for (final entry in perCategory.entries)
        CategorySummary(
          categoryId: entry.key.$1,
          categoryName: entry.key.$1 == null
              ? null
              : categoryNames[entry.key.$1],
          currency: entry.key.$2,
          incomeMinor: entry.value.incomeMinor,
          expenseMinor: entry.value.expenseMinor,
        ),
    ]..sort(_compareCategories);

    final budgetProgress = [
      for (final budget in activeBudgets)
        BudgetProgress(
          budgetId: budget.id,
          categoryId: budget.categoryId,
          categoryName: categoryNames[budget.categoryId],
          currency: budget.currency,
          limitMinor: budget.amountMinor,
          spentMinor:
              perCategory[(budget.categoryId, budget.currency)]?.expenseMinor ??
              0,
        ),
    ]..sort(_compareBudgets);

    return FinanceSummary._(
      from: from,
      to: to,
      currencyTotals: List.unmodifiable(currencyTotals),
      categoryTotals: List.unmodifiable(categoryTotals),
      budgetProgress: List.unmodifiable(budgetProgress),
      hasUncategorizedSpending: hasUncategorizedSpending,
      hasMultipleCurrencies: currencies.length > 1,
    );
  }

  static int _compareCategories(CategorySummary a, CategorySummary b) {
    final byCurrency = a.currency.compareTo(b.currency);
    if (byCurrency != 0) return byCurrency;
    final byName = (a.categoryName ?? '').compareTo(b.categoryName ?? '');
    if (byName != 0) return byName;
    return (a.categoryId ?? '').compareTo(b.categoryId ?? '');
  }

  static int _compareBudgets(BudgetProgress a, BudgetProgress b) {
    final byCurrency = a.currency.compareTo(b.currency);
    if (byCurrency != 0) return byCurrency;
    final byName = (a.categoryName ?? '').compareTo(b.categoryName ?? '');
    if (byName != 0) return byName;
    return a.categoryId.compareTo(b.categoryId);
  }
}

/// Running sums while the summary is built.
class _MutableTotals {
  int incomeMinor = 0;
  int expenseMinor = 0;
}

/// The largest 64-bit signed integer.
const int _maxInt = 0x7FFFFFFFFFFFFFFF;

/// Adds [value] to [total], stopping at [_maxInt] instead of wrapping.
///
/// Stored amounts are bounded by the service, so saturation needs a
/// pathological number of rows; it guarantees a wrong total is never negative.
int _saturatingAdd(int total, int value) {
  if (value > 0 && total > _maxInt - value) return _maxInt;
  return total + value;
}
