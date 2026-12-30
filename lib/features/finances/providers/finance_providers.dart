import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/database_providers.dart';
import '../../../core/finance/finance_service.dart';
import '../../../core/services/service_providers.dart';
import '../models/finance_drafts.dart';
import '../models/finance_filter.dart';
import '../models/finance_month_data.dart';
import '../utils/finance_display.dart';

/// The current time for Finances, injectable so tests stay deterministic.
final financeClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// The month shown by the Finances screen, kept as its first day.
class FinanceSelectedMonth extends Notifier<DateTime> {
  @override
  DateTime build() {
    final now = ref.watch(financeClockProvider)();
    return DateTime(now.year, now.month);
  }

  void previous() => state = DateTime(state.year, state.month - 1);

  void next() => state = DateTime(state.year, state.month + 1);

  void select(DateTime month) => state = DateTime(month.year, month.month);
}

final financeSelectedMonthProvider =
    NotifierProvider<FinanceSelectedMonth, DateTime>(FinanceSelectedMonth.new);

/// Everything the selected month shows: summary, transactions and categories.
///
/// All reads go through [FinanceService]; the summary already derives from the
/// stored rows, so nothing is computed in the UI beyond formatting.
final financeMonthDataProvider = FutureProvider.autoDispose<FinanceMonthData>((
  ref,
) async {
  ref.reloadWhenChanged(
    (database) => [
      database.financeTransactions,
      database.financeCategories,
      database.financeBudgets,
      database.financeBills,
      database.financeGoals,
    ],
  );
  final service = ref.watch(financeServiceProvider);
  final month = ref.watch(financeSelectedMonthProvider);
  final (from, to) = financeMonthRange(month);
  final summary = await service.getMonthSummary(month);
  final transactions = await service.listTransactions(
    from: from,
    to: to,
    limit: FinanceService.maxLimit,
  );
  final categories = await service.listActiveCategories(
    limit: FinanceService.maxLimit,
  );
  return FinanceMonthData(
    month: month,
    summary: summary,
    transactions: transactions,
    categories: categories,
    insights: await service.getInsights(month),
    bills: await service.listActiveBills(),
    goals: await service.listActiveGoals(),
  );
});

/// Which transactions of the month are listed.
class FinanceFilterController extends Notifier<FinanceFilter> {
  @override
  FinanceFilter build() {
    // Another month has other categories.
    ref.listen(financeSelectedMonthProvider, (_, _) => showSlice(null));
    return const FinanceFilter();
  }

  void showKind(String? kind) =>
      state = FinanceFilter(kind: kind, query: state.query);

  void search(String query) =>
      state = FinanceFilter(kind: state.kind, query: query, slice: state.slice);

  /// Lists only what [slice] of the chart is made of, or everything again.
  void showSlice(SpendingSlice? slice) =>
      state = FinanceFilter(query: state.query, slice: slice);

  void clear() => state = const FinanceFilter();
}

final financeFilterProvider =
    NotifierProvider<FinanceFilterController, FinanceFilter>(
      FinanceFilterController.new,
    );

/// Active categories for the category sheet, refreshed after every change.
final financeCategoriesProvider =
    FutureProvider.autoDispose<List<FinanceCategory>>((ref) {
      ref.reloadWhenChanged((database) => [database.financeCategories]);
      return ref
          .watch(financeServiceProvider)
          .listActiveCategories(limit: FinanceService.maxLimit);
    });

/// The Finances write side.
///
/// Every mutation goes through [FinanceService] and then refreshes the visible
/// state. Failures propagate to the caller, which shows one safe sentence.
class FinanceController {
  FinanceController(this._ref);

  final Ref _ref;

  FinanceService get _service => _ref.read(financeServiceProvider);

  Future<void> saveTransaction(FinanceTransactionDraft draft) async {
    final id = draft.id;
    if (id == null) {
      await _service.createTransaction(
        kind: draft.kind,
        amountMinor: draft.amountMinor,
        currency: draft.currency,
        categoryId: draft.categoryId,
        note: draft.note,
        occurredAt: draft.occurredAt,
      );
    } else {
      await _service.updateTransaction(
        id,
        kind: draft.kind,
        amountMinor: draft.amountMinor,
        currency: draft.currency,
        categoryId: draft.categoryId,
        clearCategory: draft.categoryId == null,
        note: draft.note,
        occurredAt: draft.occurredAt,
      );
    }
    _refresh();
  }

  Future<void> deleteTransaction(String id) async {
    await _service.deleteTransaction(id);
    _refresh();
  }

  Future<void> saveBudget(FinanceBudgetDraft draft) async {
    final id = draft.id;
    if (id == null) {
      await _service.createBudget(
        categoryId: draft.categoryId,
        amountMinor: draft.amountMinor,
        currency: draft.currency,
      );
    } else {
      await _service.updateBudget(
        id,
        amountMinor: draft.amountMinor,
        currency: draft.currency,
      );
    }
    _refresh();
  }

  Future<void> deleteBudget(String id) async {
    await _service.deleteBudget(id);
    _refresh();
  }

  Future<void> saveBill(FinanceBillDraft draft) async {
    final id = draft.id;
    if (id == null) {
      await _service.createBill(
        name: draft.name,
        amountMinor: draft.amountMinor,
        currency: draft.currency,
        frequency: draft.frequency,
        dueOn: draft.dueOn,
        categoryId: draft.categoryId,
        showOnCalendar: draft.showOnCalendar,
      );
    } else {
      await _service.updateBill(
        id,
        name: draft.name,
        amountMinor: draft.amountMinor,
        currency: draft.currency,
        // The same date and frequency again would restart the pattern.
        frequency: draft.isScheduleChanged ? draft.frequency : null,
        dueOn: draft.isScheduleChanged ? draft.dueOn : null,
        categoryId: draft.categoryId,
        clearCategory: draft.categoryId == null,
        showOnCalendar: draft.showOnCalendar,
      );
    }
    _refresh();
  }

  /// Pays the date that [bill] shows, so a second tap cannot pay the next one.
  Future<BillPayment> payBill(FinanceBill bill) async {
    final payment = await _service.payBill(
      bill.id,
      paidOn: _ref.read(financeClockProvider)(),
      expectedDueOn: bill.nextDueOn,
    );
    _refresh();
    return payment;
  }

  Future<void> undoBillPayment(BillPayment payment) async {
    await _service.undoBillPayment(payment);
    _refresh();
  }

  Future<void> deleteBill(String id) async {
    await _service.deleteBill(id);
    _refresh();
  }

  Future<void> restoreBill(String id) async {
    await _service.restoreBill(id);
    _refresh();
  }

  Future<void> saveGoal(FinanceGoalDraft draft) async {
    final id = draft.id;
    if (id == null) {
      await _service.createGoal(
        name: draft.name,
        targetMinor: draft.targetMinor,
        currency: draft.currency,
        targetDate: draft.targetDate,
      );
    } else {
      await _service.updateGoal(
        id,
        name: draft.name,
        targetMinor: draft.targetMinor,
        targetDate: draft.targetDate,
        clearTargetDate: draft.targetDate == null,
      );
    }
    _refresh();
  }

  /// Adds to what is saved, or takes out when [amountMinor] is negative.
  Future<void> addToGoal(String id, int amountMinor) async {
    await _service.addToGoal(id, amountMinor);
    _refresh();
  }

  Future<void> deleteGoal(String id) async {
    await _service.deleteGoal(id);
    _refresh();
  }

  Future<void> restoreGoal(String id) async {
    await _service.restoreGoal(id);
    _refresh();
  }

  Future<void> createCategory({
    required String name,
    required String kind,
  }) async {
    await _service.createCategory(name: name, kind: kind);
    _refresh();
  }

  Future<void> renameCategory(String id, String name) async {
    await _service.renameCategory(id, name);
    _refresh();
  }

  Future<void> deleteCategory(String id) async {
    await _service.deleteCategory(id);
    _refresh();
  }

  void _refresh() {
    _ref.invalidate(financeMonthDataProvider);
    _ref.invalidate(financeCategoriesProvider);
  }
}

final financeControllerProvider = Provider<FinanceController>(
  FinanceController.new,
);
