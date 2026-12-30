import '../../../core/database/app_database.dart';
import '../../../core/finance/finance_insights.dart';
import '../../../core/finance/finance_service.dart';
import '../../../core/finance/finance_summary.dart';

/// Everything one month of the Finances screen shows.
class FinanceMonthData {
  const FinanceMonthData({
    required this.month,
    required this.summary,
    required this.transactions,
    required this.categories,
    required this.insights,
    required this.bills,
    required this.goals,
  });

  /// The first day of the shown month.
  final DateTime month;

  /// Verified totals, budget progress and data flags of the month.
  final FinanceSummary summary;

  /// Active transactions of the month, newest first.
  final List<FinanceTransaction> transactions;

  /// Active categories, in name order.
  final List<FinanceCategory> categories;

  /// Recent months, shares and what is safe to spend, per currency.
  final FinanceInsights insights;

  /// Active bills, soonest due first.
  final List<FinanceBill> bills;

  /// Active savings goals, oldest first.
  final List<FinanceGoal> goals;

  /// Whether the transaction list hit its read limit, so older rows of the
  /// month are not shown while the summary still counts them.
  bool get transactionsTruncated =>
      transactions.length >= FinanceService.maxLimit;

  /// Whether neither this month nor the ones before it have anything to show.
  bool get isEmpty =>
      summary.currencyTotals.isEmpty &&
      summary.budgetProgress.isEmpty &&
      transactions.isEmpty &&
      insights.currencies.isEmpty &&
      bills.isEmpty &&
      goals.isEmpty;

  /// The currency a new entry starts with.
  ///
  /// The first currency already in use, so entries stay in one currency by
  /// default; USD only when nothing exists yet.
  String get defaultCurrency {
    if (summary.currencyTotals.isNotEmpty) {
      return summary.currencyTotals.first.currency;
    }
    if (summary.budgetProgress.isNotEmpty) {
      return summary.budgetProgress.first.currency;
    }
    if (insights.currencies.isNotEmpty) {
      return insights.currencies.first.currency;
    }
    if (bills.isNotEmpty) return bills.first.currency;
    if (goals.isNotEmpty) return goals.first.currency;
    return 'USD';
  }
}
