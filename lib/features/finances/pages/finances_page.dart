import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/finance/finance_summary.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/app_haptics.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/section_fab.dart';
import '../../../shared/widgets/two_pane_layout.dart';
import '../../settings/controllers/currency_controller.dart';
import '../../settings/controllers/manual_input_controller.dart';
import '../models/finance_filter.dart';
import '../models/finance_month_data.dart';
import '../providers/finance_providers.dart';
import '../utils/finance_display.dart';
import '../widgets/finance_bill_sheet.dart';
import '../widgets/finance_budget_section.dart';
import '../widgets/finance_budget_sheet.dart';
import '../widgets/finance_cash_flow_chart.dart';
import '../widgets/finance_categories_sheet.dart';
import '../widgets/finance_goal_sheet.dart';
import '../widgets/finance_month_header.dart';
import '../widgets/finance_plans_section.dart';
import '../widgets/finance_sheet_form.dart';
import '../widgets/finance_spending_chart.dart';
import '../widgets/finance_summary_section.dart';
import '../widgets/finance_transaction_section.dart';
import '../widgets/finance_transaction_sheet.dart';
import '../widgets/scan_receipt_helper.dart';

/// Finances: the month's summary, budgets and transactions.
///
/// Every read and write goes through [FinanceService] via the Finances
/// providers; the page only formats verified figures and shows plain,
/// friendly states for loading, empty and failure.
class FinancesPage extends ConsumerWidget {
  const FinancesPage({super.key});

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(financeMonthDataProvider);
    try {
      await ref.read(financeMonthDataProvider.future);
    } catch (_) {
      // The page shows its own safe error state.
    }
  }

  Future<void> _openSheet(BuildContext context, Widget sheet) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => sheet,
      );

  Future<void> _openTransactionSheet(
    BuildContext context,
    WidgetRef ref,
    FinanceMonthData data, {
    FinanceTransaction? existing,
  }) => _openSheet(
    context,
    FinanceTransactionSheet(
      existing: existing,
      categories: data.categories,
      defaultCurrency: ref.read(defaultCurrencyProvider),
      now: ref.read(financeClockProvider)(),
    ),
  );

  Future<void> _openBudgetSheet(
    BuildContext context,
    WidgetRef ref,
    FinanceMonthData data, {
    BudgetProgress? existing,
  }) => _openSheet(
    context,
    FinanceBudgetSheet(
      existing: existing,
      categories: data.categories,
      budgetedCategoryIds: {
        for (final item in data.summary.budgetProgress) item.categoryId,
      },
      defaultCurrency: ref.read(defaultCurrencyProvider),
    ),
  );

  Future<void> _openBillSheet(
    BuildContext context,
    WidgetRef ref,
    FinanceMonthData data, {
    FinanceBill? existing,
  }) => _openSheet(
    context,
    FinanceBillSheet(
      existing: existing,
      categories: data.categories,
      defaultCurrency: ref.read(defaultCurrencyProvider),
      now: ref.read(financeClockProvider)(),
    ),
  );

  Future<void> _openGoalSheet(
    BuildContext context,
    WidgetRef ref, {
    FinanceGoal? existing,
  }) => _openSheet(
    context,
    FinanceGoalSheet(
      existing: existing,
      defaultCurrency: ref.read(defaultCurrencyProvider),
      now: ref.read(financeClockProvider)(),
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(financeMonthDataProvider);
    final loaded = data.value;
    final showManualInput =
        ref.watch(manualInputButtonsControllerProvider).value ?? false;

    return Stack(
      children: [
        Column(
          children: [
            FinanceMonthHeader(
              onManageCategories: loaded == null
                  ? null
                  : () => _openSheet(context, const FinanceCategoriesSheet()),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () => _refresh(ref),
                child: data.when(
                  skipLoadingOnRefresh: true,
                  skipLoadingOnReload: true,
                  loading: () => const _FinanceLoading(),
                  error: (_, _) => _FinanceMessage(
                    child: EmptyState(
                      icon: Symbols.error_rounded,
                      title: 'Your finances could not be loaded',
                      message:
                          'Something went wrong while reading your finances. '
                          'Nothing was changed.',
                      action: TextButton(
                        onPressed: () =>
                            ref.invalidate(financeMonthDataProvider),
                        child: const Text('Try again'),
                      ),
                    ),
                  ),
                  data: (data) => _FinanceList(
                    data: data,
                    now: ref.read(financeClockProvider)(),
                    onAddTransaction: () =>
                        _openTransactionSheet(context, ref, data),
                    onOpenTransaction: (transaction) => _openTransactionSheet(
                      context,
                      ref,
                      data,
                      existing: transaction,
                    ),
                    onAddBudget: () => _openBudgetSheet(context, ref, data),
                    onOpenBudget: (progress) => _openBudgetSheet(
                      context,
                      ref,
                      data,
                      existing: progress,
                    ),
                    onOpenSheet: (sheet) => _openSheet(context, sheet),
                  ),
                ),
              ),
            ),
          ],
        ),
        if (loaded != null)
          SectionFab(
            fabKey: const ValueKey('finances-add-fab'),
            tooltip: showManualInput ? 'Add to finances' : 'Scan receipt',
            actions: [
              SectionFabAction(
                key: const ValueKey('finances-scan-receipt'),
                icon: Symbols.document_scanner_rounded,
                label: 'Scan receipt',
                onPressed: () => scanReceiptToTransaction(
                  context: context,
                  ref: ref,
                  data: loaded,
                ),
              ),
              if (showManualInput) ...[
                SectionFabAction(
                  key: const ValueKey('finances-add-transaction'),
                  icon: Symbols.receipt_long_rounded,
                  label: 'Transaction',
                  onPressed: () => _openTransactionSheet(context, ref, loaded),
                ),
                SectionFabAction(
                  key: const ValueKey('finances-add-budget'),
                  icon: Symbols.savings_rounded,
                  label: 'Budget',
                  onPressed: () => _openBudgetSheet(context, ref, loaded),
                ),
                SectionFabAction(
                  key: const ValueKey('finances-add-bill'),
                  icon: Symbols.event_repeat_rounded,
                  label: 'Bill',
                  onPressed: () => _openBillSheet(context, ref, loaded),
                ),
                SectionFabAction(
                  key: const ValueKey('finances-add-goal'),
                  icon: Symbols.flag_rounded,
                  label: 'Goal',
                  onPressed: () => _openGoalSheet(context, ref),
                ),
              ],
            ],
          ),
      ],
    );
  }
}

class _FinanceList extends ConsumerWidget {
  const _FinanceList({
    required this.data,
    required this.now,
    required this.onAddTransaction,
    required this.onOpenTransaction,
    required this.onAddBudget,
    required this.onOpenBudget,
    required this.onOpenSheet,
  });

  final FinanceMonthData data;
  final DateTime now;
  final VoidCallback onAddTransaction;
  final ValueChanged<FinanceTransaction> onOpenTransaction;
  final VoidCallback onAddBudget;
  final ValueChanged<BudgetProgress> onOpenBudget;
  final ValueChanged<Widget> onOpenSheet;

  Future<void> _pay(
    BuildContext context,
    WidgetRef ref,
    FinanceBill bill,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final controller = ref.read(financeControllerProvider);
    try {
      final payment = await controller.payBill(bill);
      unawaited(AppHaptics.success());
      showFinanceUndo(
        messenger,
        message: '"${bill.name}" paid. It was added to your expenses.',
        undo: () => controller.undoBillPayment(payment),
        failure: 'The payment could not be undone.',
      );
    } catch (error) {
      if (!messenger.mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            financeErrorMessage(
              error,
              'The bill could not be marked paid. Nothing was changed.',
            ),
          ),
        ),
      );
    }
  }

  void _openBill([FinanceBill? bill]) => onOpenSheet(
    FinanceBillSheet(
      existing: bill,
      categories: data.categories,
      defaultCurrency: data.defaultCurrency,
      now: now,
    ),
  );

  void _openGoal([FinanceGoal? goal]) => onOpenSheet(
    FinanceGoalSheet(
      existing: goal,
      defaultCurrency: data.defaultCurrency,
      now: now,
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final slice = ref.watch(
      financeFilterProvider.select((filter) => filter.slice),
    );
    const gap = SizedBox(height: AppSpacing.xl);
    return _FinanceColumns(
      listKey: const ValueKey('finances-list'),
      physics: const AlwaysScrollableScrollPhysics(),
      overview: [
        FinanceSummarySection(
          summary: data.summary,
          month: data.month,
          insights: data.insights,
        ),
        for (final item in data.insights.currencies) ...[
          if (item.shares.isNotEmpty) ...[
            gap,
            FinanceSpendingChart(
              slices: SpendingSlice.of(item, data.categories),
              selected: slice?.currency == item.currency ? slice : null,
              onSelected: ref.read(financeFilterProvider.notifier).showSlice,
            ),
          ],
          if (item.months.any(
            (flow) => flow.incomeMinor > 0 || flow.expenseMinor > 0,
          )) ...[
            gap,
            FinanceCashFlowChart(insights: item),
          ],
        ],
      ],
      activity: [
        FinanceTransactionSection(
          transactions: data.transactions,
          categories: data.categories,
          now: now,
          onAdd: onAddTransaction,
          onOpen: onOpenTransaction,
          truncated: data.transactionsTruncated,
        ),
        gap,
        FinanceBudgetSection(
          progress: data.summary.budgetProgress,
          onAdd: onAddBudget,
          onOpen: onOpenBudget,
        ),
        gap,
        FinanceBillSection(
          bills: data.bills,
          now: now,
          onAdd: _openBill,
          onOpen: _openBill,
          onPay: (bill) => _pay(context, ref, bill),
        ),
        gap,
        FinanceGoalSection(
          goals: data.goals,
          onAdd: _openGoal,
          onOpen: _openGoal,
          onChangeSaved: (goal) =>
              onOpenSheet(FinanceGoalAmountSheet(goal: goal)),
        ),
      ],
    );
  }
}

/// The overview beside the transactions on wide windows, above them otherwise.
class _FinanceColumns extends StatelessWidget {
  const _FinanceColumns({
    required this.listKey,
    required this.physics,
    required this.overview,
    required this.activity,
  });

  final Key listKey;
  final ScrollPhysics physics;
  final List<Widget> overview;
  final List<Widget> activity;

  @override
  Widget build(BuildContext context) {
    if (!TwoPaneLayout.isWide(context)) {
      return _list(context, [
        ...overview,
        const SizedBox(height: AppSpacing.xl),
        ...activity,
      ], key: listKey);
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: _list(context, overview, key: listKey, inRow: true)),
        Expanded(child: _list(context, activity, inRow: true)),
      ],
    );
  }

  Widget _list(
    BuildContext context,
    List<Widget> children, {
    Key? key,
    bool inRow = false,
  }) {
    // Not a lazy list: the sections are few, and a filter that scrolls out of
    // view must keep its text.
    return SingleChildScrollView(
      key: key,
      // Two lists side by side cannot share the page's scroll controller.
      primary: inRow ? false : null,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      physics: physics,
      padding: EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.sm,
        AppSpacing.xl,
        AppSpacing.xxxl + AppSpacing.xl + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

/// Centers a message and keeps it scrollable so pull-to-refresh still works.
class _FinanceMessage extends StatelessWidget {
  const _FinanceMessage({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
        child: child,
      ),
    );
  }
}

/// A placeholder shaped like the summary, budgets and transactions.
class _FinanceLoading extends StatelessWidget {
  const _FinanceLoading();

  @override
  Widget build(BuildContext context) {
    return AppSkeleton(
      label: 'Loading finances',
      child: const _FinanceColumns(
        listKey: ValueKey('finances-loading'),
        physics: NeverScrollableScrollPhysics(),
        overview: [
          SkeletonTile(lines: 4),
          SizedBox(height: AppSpacing.xl),
          SkeletonBox(widthFactor: 0.4, height: AppSpacing.lg),
          SizedBox(height: AppSpacing.sm),
          SkeletonTile(lines: 3),
        ],
        activity: [
          SkeletonBox(widthFactor: 0.4, height: AppSpacing.lg),
          SizedBox(height: AppSpacing.sm),
          SkeletonTile(leading: true),
        ],
      ),
    );
  }
}
