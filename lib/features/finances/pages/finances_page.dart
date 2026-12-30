import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/finance/finance_summary.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/two_pane_layout.dart';
import '../models/finance_month_data.dart';
import '../providers/finance_providers.dart';
import '../widgets/finance_budget_section.dart';
import '../widgets/finance_budget_sheet.dart';
import '../widgets/finance_categories_sheet.dart';
import '../widgets/finance_month_header.dart';
import '../widgets/finance_summary_section.dart';
import '../widgets/finance_transaction_section.dart';
import '../widgets/finance_transaction_sheet.dart';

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

  Future<void> _openTransactionSheet(
    BuildContext context,
    WidgetRef ref,
    FinanceMonthData data, {
    FinanceTransaction? existing,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => FinanceTransactionSheet(
        existing: existing,
        categories: data.categories,
        defaultCurrency: data.defaultCurrency,
        now: ref.read(financeClockProvider)(),
      ),
    );
  }

  Future<void> _openBudgetSheet(
    BuildContext context,
    FinanceMonthData data, {
    BudgetProgress? existing,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => FinanceBudgetSheet(
        existing: existing,
        categories: data.categories,
        budgetedCategoryIds: {
          for (final item in data.summary.budgetProgress) item.categoryId,
        },
        defaultCurrency: data.defaultCurrency,
      ),
    );
  }

  Future<void> _openCategoriesSheet(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => const FinanceCategoriesSheet(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(financeMonthDataProvider);
    final loaded = data.value;

    return Column(
      children: [
        FinanceMonthHeader(
          onAddTransaction: loaded == null
              ? null
              : () => _openTransactionSheet(context, ref, loaded),
          onManageCategories: loaded == null
              ? null
              : () => _openCategoriesSheet(context),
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
                    onPressed: () => ref.invalidate(financeMonthDataProvider),
                    child: const Text('Try again'),
                  ),
                ),
              ),
              data: (data) => data.isEmpty
                  ? _FinanceMessage(
                      child: EmptyState(
                        icon: Symbols.account_balance_wallet_rounded,
                        title: 'No finances yet',
                        message:
                            'Record income and expenses to see your month at '
                            'a glance.',
                        action: Wrap(
                          spacing: AppSpacing.sm,
                          alignment: WrapAlignment.center,
                          children: [
                            FilledButton(
                              onPressed: () =>
                                  _openTransactionSheet(context, ref, data),
                              child: const Text('Add transaction'),
                            ),
                            TextButton(
                              onPressed: () => _openBudgetSheet(context, data),
                              child: const Text('Add budget'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : _FinanceList(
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
                      onAddBudget: () => _openBudgetSheet(context, data),
                      onOpenBudget: (progress) =>
                          _openBudgetSheet(context, data, existing: progress),
                    ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FinanceList extends StatelessWidget {
  const _FinanceList({
    required this.data,
    required this.now,
    required this.onAddTransaction,
    required this.onOpenTransaction,
    required this.onAddBudget,
    required this.onOpenBudget,
  });

  final FinanceMonthData data;
  final DateTime now;
  final VoidCallback onAddTransaction;
  final ValueChanged<FinanceTransaction> onOpenTransaction;
  final VoidCallback onAddBudget;
  final ValueChanged<BudgetProgress> onOpenBudget;

  @override
  Widget build(BuildContext context) {
    return _FinanceColumns(
      listKey: const ValueKey('finances-list'),
      physics: const AlwaysScrollableScrollPhysics(),
      overview: [
        FinanceSummarySection(summary: data.summary, month: data.month),
        const SizedBox(height: AppSpacing.xl),
        FinanceBudgetSection(
          progress: data.summary.budgetProgress,
          onAdd: onAddBudget,
          onOpen: onOpenBudget,
        ),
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
    return ListView(
      key: key,
      // Two lists side by side cannot share the page's scroll controller.
      primary: inRow ? false : null,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      physics: physics,
      padding: EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.sm,
        AppSpacing.xl,
        AppSpacing.xxxl + MediaQuery.paddingOf(context).bottom,
      ),
      children: children,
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
