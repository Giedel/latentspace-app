import '../../../core/database/app_database.dart';
import '../../../core/finance/finance_service.dart';
import '../../../core/finance/finance_summary.dart';

/// Everything one month of the Finances screen shows.
class FinanceMonthData {
  const FinanceMonthData({
    required this.month,
    required this.summary,
    required this.transactions,
    required this.categories,
  });

  /// The first day of the shown month.
  final DateTime month;

  /// Verified totals, budget progress and data flags of the month.
  final FinanceSummary summary;

  /// Active transactions of the month, newest first.
  final List<FinanceTransaction> transactions;

  /// Active categories, in name order.
  final List<FinanceCategory> categories;

  /// Whether the transaction list hit its read limit, so older rows of the
  /// month are not shown while the summary still counts them.
  bool get transactionsTruncated =>
      transactions.length >= FinanceService.maxLimit;

  /// Whether the month has nothing to show yet.
  bool get isEmpty =>
      summary.currencyTotals.isEmpty &&
      summary.budgetProgress.isEmpty &&
      transactions.isEmpty;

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
    return 'USD';
  }
}
