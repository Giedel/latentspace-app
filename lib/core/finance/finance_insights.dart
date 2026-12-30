import '../database/app_database.dart';
import 'finance_summary.dart';

/// Income and expense of one month, in one currency.
class MonthFlow {
  const MonthFlow({
    required this.month,
    required this.incomeMinor,
    required this.expenseMinor,
  });

  /// The first day of the month, as a UTC midnight.
  final DateTime month;
  final int incomeMinor;
  final int expenseMinor;
}

/// One category's part of a month's spending.
class SpendingShare {
  const SpendingShare({
    required this.categoryId,
    required this.categoryName,
    required this.expenseMinor,
    required this.percent,
  });

  /// Null for spending without an active category.
  final String? categoryId;
  final String? categoryName;
  final int expenseMinor;

  /// A whole percentage. The shares of one currency add up to 100.
  final int percent;
}

/// How a month's spending compares with the month before.
class SpendingChange {
  const SpendingChange({
    required this.previousMinor,
    required this.percent,
    required this.isSameDays,
  });

  final int previousMinor;

  /// Above zero when more was spent.
  final int percent;

  /// Whether only the same days of the month before count, because this month
  /// is not over yet.
  final bool isSameDays;
}

/// What the budgets leave for the rest of the current month.
class SafeToSpend {
  const SafeToSpend({required this.leftMinor, required this.daysLeft});

  /// What is left of all budgets. A budget that is used up counts as zero.
  final int leftMinor;

  /// The days left in the month, with today.
  final int daysLeft;

  /// Rounded down, so spending it every day never goes over.
  int get perDayMinor => leftMinor ~/ daysLeft;
}

/// The insights of one currency.
class CurrencyInsights {
  const CurrencyInsights({
    required this.currency,
    required this.months,
    required this.shares,
    required this.change,
    required this.safeToSpend,
  });

  final String currency;

  /// The last months up to the selected one, oldest first.
  final List<MonthFlow> months;

  /// Largest first.
  final List<SpendingShare> shares;

  /// Null when nothing was spent in the month before.
  final SpendingChange? change;

  /// Null when the month is not the current one or has no budget.
  final SafeToSpend? safeToSpend;
}

/// What a month's figures mean, each currency on its own.
///
/// Like [FinanceSummary], it only uses stored rows and never converts one
/// currency into another.
class FinanceInsights {
  const FinanceInsights._(this.currencies);

  static const monthCount = 6;

  /// Every currency with transactions or budgets, sorted by code.
  final List<CurrencyInsights> currencies;

  CurrencyInsights? of(String currency) {
    for (final insights in currencies) {
      if (insights.currency == currency) return insights;
    }
    return null;
  }

  /// The first month that [calculate] needs transactions from.
  static DateTime firstMonth(DateTime month) =>
      DateTime.utc(month.year, month.month - monthCount + 1);

  /// Calculates the insights of [month] as seen on the date of [today].
  factory FinanceInsights.calculate({
    required DateTime month,
    required DateTime today,
    required List<FinanceTransaction> transactions,
    required List<FinanceCategory> categories,
    required List<FinanceBudget> budgets,
  }) {
    FinanceSummary summaryOf(DateTime from, DateTime to) =>
        FinanceSummary.calculate(
          from: from,
          to: to,
          transactions: transactions,
          categories: categories,
          budgets: budgets,
        );

    final start = DateTime.utc(month.year, month.month);
    final end = DateTime.utc(month.year, month.month + 1);
    final before = DateTime.utc(month.year, month.month - 1);
    final day = DateTime.utc(today.year, today.month, today.day);
    final isCurrent = !day.isBefore(start) && day.isBefore(end);

    final months = [
      for (var i = monthCount - 1; i >= 0; i--)
        summaryOf(
          DateTime.utc(month.year, month.month - i),
          DateTime.utc(month.year, month.month - i + 1),
        ),
    ];
    final current = months.last;
    var previousEnd = start;
    if (isCurrent) {
      final sameDay = before.add(Duration(days: day.day));
      if (sameDay.isBefore(start)) previousEnd = sameDay;
    }
    final previous = summaryOf(before, previousEnd);

    final codes = {
      for (final summary in months)
        for (final total in summary.currencyTotals) total.currency,
      for (final budget in current.budgetProgress) budget.currency,
    }.toList()..sort();
    return FinanceInsights._([
      for (final code in codes)
        CurrencyInsights(
          currency: code,
          months: [
            for (final summary in months)
              MonthFlow(
                month: summary.from,
                incomeMinor: summary.totalsFor(code)?.incomeMinor ?? 0,
                expenseMinor: summary.totalsFor(code)?.expenseMinor ?? 0,
              ),
          ],
          shares: _shares(current, code),
          change: _change(
            current.totalsFor(code)?.expenseMinor ?? 0,
            previous.totalsFor(code)?.expenseMinor ?? 0,
            isSameDays: previousEnd != start,
          ),
          safeToSpend: isCurrent
              ? _safeToSpend(current, code, end.difference(day).inDays)
              : null,
        ),
    ]);
  }

  static List<SpendingShare> _shares(FinanceSummary summary, String currency) {
    // Spending without an active category is one share, whatever its old id.
    final spent = <String?, ({String? name, BigInt minor})>{};
    for (final total in summary.categoryTotals) {
      if (total.currency != currency || total.expenseMinor == 0) continue;
      final id = total.categoryName == null ? null : total.categoryId;
      final sum = spent[id]?.minor ?? BigInt.zero;
      spent[id] = (
        name: total.categoryName,
        minor: sum + BigInt.from(total.expenseMinor),
      );
    }
    final entries = spent.entries.toList()
      ..sort((a, b) {
        final byAmount = b.value.minor.compareTo(a.value.minor);
        return byAmount != 0
            ? byAmount
            : (a.value.name ?? '').compareTo(b.value.name ?? '');
      });
    final all = entries.fold(BigInt.zero, (sum, e) => sum + e.value.minor);
    final hundred = BigInt.from(100);

    // Round down, then give what is missing to the largest remainders.
    final percents = [
      for (final entry in entries) (entry.value.minor * hundred ~/ all).toInt(),
    ];
    final byRemainder = [for (var i = 0; i < entries.length; i++) i]
      ..sort(
        (a, b) => (entries[b].value.minor * hundred % all).compareTo(
          entries[a].value.minor * hundred % all,
        ),
      );
    final missing =
        100 - percents.fold<int>(0, (sum, percent) => sum + percent);
    for (final index in byRemainder.take(missing)) {
      percents[index]++;
    }
    return [
      for (final (index, entry) in entries.indexed)
        SpendingShare(
          categoryId: entry.key,
          categoryName: entry.value.name,
          expenseMinor: entry.value.minor.toInt(),
          percent: percents[index],
        ),
    ];
  }

  static SpendingChange? _change(
    int spent,
    int previous, {
    required bool isSameDays,
  }) {
    if (previous == 0) return null;
    return SpendingChange(
      previousMinor: previous,
      percent: ((spent - previous) / previous * 100).round(),
      isSameDays: isSameDays,
    );
  }

  static SafeToSpend? _safeToSpend(
    FinanceSummary summary,
    String currency,
    int daysLeft,
  ) {
    final budgets = summary.budgetProgress.where(
      (budget) => budget.currency == currency,
    );
    if (budgets.isEmpty) return null;
    return SafeToSpend(
      leftMinor: budgets.fold(
        0,
        (sum, budget) =>
            sum + (budget.remainingMinor > 0 ? budget.remainingMinor : 0),
      ),
      daysLeft: daysLeft,
    );
  }
}
