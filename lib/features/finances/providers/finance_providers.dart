import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/database_providers.dart';
import '../../../core/finance/finance_service.dart';
import '../../../core/services/service_providers.dart';
import '../models/finance_drafts.dart';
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
  );
});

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
