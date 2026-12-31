import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/database_providers.dart';
import '../../../core/finance/finance_insights.dart';
import '../../../core/finance/finance_service.dart';
import '../../../core/finance/finance_summary.dart';
import '../../../core/scheduling/upcoming_agenda.dart';
import '../../../core/services/service_providers.dart';
import '../../finances/providers/finance_providers.dart';
import '../../library/providers/library_providers.dart';
import '../../planner/providers/planner_providers.dart';

/// Today's events and reminders that are not over yet: those with a time
/// first, then those that take the whole day.
final homeTodayProvider = FutureProvider.autoDispose<List<UpcomingItem>>((
  ref,
) async {
  ref.reloadWhenChanged(
    (database) => [database.scheduleEvents, database.reminders],
  );
  final now = ref.watch(plannerClockProvider)();
  final items = await ref
      .watch(schedulingServiceProvider)
      .getCalendar(
        DateTime(now.year, now.month, now.day),
        DateTime(now.year, now.month, now.day + 1),
      );
  final open = [
    for (final item in items)
      if (item.kind != UpcomingKind.todo &&
          (item.allDay || !(item.endAt ?? item.at).isBefore(now)))
        item,
  ];
  return [
    ...open.where((item) => !item.allDay),
    ...open.where((item) => item.allDay),
  ];
});

/// The current month in one currency.
class HomeFinance {
  const HomeFinance({
    required this.currency,
    required this.spentMinor,
    required this.safeToSpend,
    required this.budgetSpentMinor,
    required this.budgetLimitMinor,
    this.budgetProgress = const [],
  });

  final String currency;
  final int spentMinor;
  final SafeToSpend? safeToSpend;
  final int budgetSpentMinor;

  /// Zero without a budget.
  final int budgetLimitMinor;

  /// Individual budgets in [currency], used to divide each by its own period.
  final List<BudgetProgress> budgetProgress;

  static List<HomeFinance> of(
    FinanceSummary summary,
    FinanceInsights insights,
  ) => [
    for (final item in insights.currencies)
      if (summary.totalsFor(item.currency) != null || item.safeToSpend != null)
        HomeFinance(
          currency: item.currency,
          spentMinor: summary.totalsFor(item.currency)?.expenseMinor ?? 0,
          safeToSpend: item.safeToSpend,
          budgetSpentMinor: _sum(summary, item.currency, (b) => b.spentMinor),
          budgetLimitMinor: _sum(summary, item.currency, (b) => b.limitMinor),
          budgetProgress: [
            for (final budget in summary.budgetProgress)
              if (budget.currency == item.currency) budget,
          ],
        ),
  ];

  static int _sum(
    FinanceSummary summary,
    String currency,
    int Function(BudgetProgress budget) amount,
  ) => summary.budgetProgress
      .where((budget) => budget.currency == currency)
      .fold(0, (sum, budget) => sum + amount(budget));
}

/// Active bills that are overdue or due today (UTC calendar-date compare).
final homeAttentionBillsProvider = FutureProvider.autoDispose<List<FinanceBill>>(
  (ref) async {
    ref.reloadWhenChanged((database) => [database.financeBills]);
    final service = ref.watch(financeServiceProvider);
    final now = ref.watch(financeClockProvider)();
    final today = DateTime.utc(now.year, now.month, now.day);
    final bills = await service.listActiveBills();
    return [
      for (final bill in bills)
        if (!bill.nextDueOn.isAfter(today)) bill,
    ]..sort((a, b) => a.nextDueOn.compareTo(b.nextDueOn));
  },
);

/// What was spent in the current month, whatever month Finances shows.
final homeFinanceProvider = FutureProvider.autoDispose<List<HomeFinance>>((
  ref,
) async {
  ref.reloadWhenChanged(
    (database) => [
      database.financeTransactions,
      database.financeCategories,
      database.financeBudgets,
    ],
  );
  final service = ref.watch(financeServiceProvider);
  final month = ref.watch(financeClockProvider)();
  return HomeFinance.of(
    await service.getMonthSummary(month),
    await service.getInsights(month),
  );
});

/// What the form for a new expense needs.
typedef ExpenseFormData = ({List<FinanceCategory> categories, String currency});

/// Reads the categories, and the currency in use, for a new expense.
Future<ExpenseFormData> loadExpenseForm(WidgetRef ref) async {
  final service = ref.read(financeServiceProvider);
  final insights = await service.getInsights(ref.read(financeClockProvider)());
  return (
    categories: await service.listActiveCategories(
      limit: FinanceService.maxLimit,
    ),
    currency: insights.currencies.isEmpty
        ? 'USD'
        : insights.currencies.first.currency,
  );
}

/// A few notes for Home: pinned ones first, then those changed last.
final homeNotesProvider = FutureProvider.autoDispose<List<Note>>((ref) async {
  ref.reloadWhenChanged((database) => [database.notes]);
  final notes = await ref.watch(notesServiceProvider).listActiveNotes();
  return pinnedFirst(notes).take(3).toList();
});
