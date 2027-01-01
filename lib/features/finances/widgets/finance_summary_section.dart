import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/finance/exchange_rate_service.dart';
import '../../../core/finance/finance_insights.dart';
import '../../../core/finance/finance_summary.dart';
import '../../../core/theme/app_status_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_icon_badge.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../../shared/widgets/section_header.dart';
import '../../settings/controllers/currency_controller.dart';
import '../providers/budget_period_provider.dart';
import '../utils/finance_display.dart';

/// Income, expense and net for the selected month in the user's chosen currency.
///
/// Amounts recorded in other currencies are converted using live cached rates
/// from [exchangeRatesProvider] so only the selected display currency is shown.
class FinanceSummarySection extends ConsumerWidget {
  const FinanceSummarySection({
    super.key,
    required this.summary,
    required this.month,
    required this.insights,
  });

  final FinanceSummary summary;
  final DateTime month;
  final FinanceInsights insights;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final targetCurrency = ref.watch(defaultCurrencyProvider);
    final rates = ref.watch(exchangeRatesProvider).value;
    final periods = ref.watch(budgetPeriodsProvider);
    final combined = _combineToCurrency(
      summary.currencyTotals,
      targetCurrency: targetCurrency,
      rates: rates,
    );
    final dailyRemaining = _dailyRemainingBudget(
      summary.budgetProgress,
      targetCurrency: targetCurrency,
      rates: rates,
      periods: periods,
      month: month,
    );

    final leftOut = financeLeftOutNotice(
      [
        for (final total in summary.currencyTotals) total.currency,
        for (final budget in summary.budgetProgress) budget.currency,
      ],
      target: targetCurrency,
      rates: rates,
    );

    return Column(
      key: const ValueKey('finances-summary'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(title: 'Summary'),
        _CurrencyCard(
          total: combined,
          month: month,
          change: insights.of(targetCurrency)?.change,
        ),
        if (dailyRemaining != null) ...[
          const SizedBox(height: AppSpacing.sm),
          _SafeToSpendCard(
            perDayMinor: dailyRemaining,
            currency: targetCurrency,
          ),
        ],
        if (leftOut != null) ...[
          const SizedBox(height: AppSpacing.xs),
          _FinanceNotice(
            key: const ValueKey('finances-left-out'),
            icon: Symbols.currency_exchange_rounded,
            message: leftOut,
          ),
        ],
        if (summary.hasUncategorizedSpending) ...[
          const SizedBox(height: AppSpacing.xs),
          const _FinanceNotice(
            key: ValueKey('finances-uncategorized'),
            icon: Symbols.label_off_rounded,
            message:
                'Some spending has no category, so category totals are '
                'incomplete.',
          ),
        ],
      ],
    );
  }

  static CurrencySummary _combineToCurrency(
    List<CurrencySummary> totals, {
    required String targetCurrency,
    required ExchangeRatesSnapshot? rates,
  }) {
    var incomeMinor = 0;
    var expenseMinor = 0;
    for (final total in totals) {
      if (total.currency == targetCurrency) {
        incomeMinor += total.incomeMinor;
        expenseMinor += total.expenseMinor;
        continue;
      }
      if (rates == null) continue;
      final convertedIncome = rates.convertMinorUnits(
        minorUnits: total.incomeMinor,
        fromCurrency: total.currency,
        toCurrency: targetCurrency,
      );
      final convertedExpense = rates.convertMinorUnits(
        minorUnits: total.expenseMinor,
        fromCurrency: total.currency,
        toCurrency: targetCurrency,
      );
      if (convertedIncome != null) incomeMinor += convertedIncome;
      if (convertedExpense != null) expenseMinor += convertedExpense;
    }
    return CurrencySummary(
      currency: targetCurrency,
      incomeMinor: incomeMinor,
      expenseMinor: expenseMinor,
    );
  }

  /// Sums each budget's remaining amount divided by its own period
  /// (`7` days for weekly, days-in-month for monthly), converted to
  /// [targetCurrency].
  static int? _dailyRemainingBudget(
    List<BudgetProgress> budgets, {
    required String targetCurrency,
    required ExchangeRatesSnapshot? rates,
    required Map<String, BudgetPeriod> periods,
    required DateTime month,
  }) {
    if (budgets.isEmpty) return null;
    var totalDaily = 0;
    for (final budget in budgets) {
      final period = periods[budget.categoryId] ?? BudgetPeriod.monthly;
      final remaining = budget.remainingMinor > 0 ? budget.remainingMinor : 0;
      final dailyInSource = period.dailyMinor(remaining, month: month);
      if (budget.currency == targetCurrency) {
        totalDaily += dailyInSource;
        continue;
      }
      if (rates == null) continue;
      final converted = rates.convertMinorUnits(
        minorUnits: dailyInSource,
        fromCurrency: budget.currency,
        toCurrency: targetCurrency,
      );
      if (converted != null) totalDaily += converted;
    }
    return totalDaily;
  }
}

class _CurrencyCard extends StatelessWidget {
  const _CurrencyCard({
    required this.total,
    required this.month,
    required this.change,
  });

  final CurrencySummary total;
  final DateTime month;
  final SpendingChange? change;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final net = total.netMinor;

    return AppSurface(
      tone: AppSurfaceTone.plain,
      elevated: true,
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Symbols.account_balance_wallet_rounded,
                size: AppSizes.iconSm,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: AppSpacing.xs),
              Text(
                total.currency,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Text(
                'Net',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            financeMoneyLabel(net, total.currency),
            key: ValueKey('finances-net-${total.currency}'),
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
              height: 1.1,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _Figure(
                  icon: Symbols.arrow_upward_rounded,
                  label: 'Income',
                  amount: financeMoneyLabel(total.incomeMinor, total.currency),
                  color: colors.primary,
                ),
              ),
              Container(
                width: AppSizes.hairline,
                height: 40,
                color: colors.outlineVariant.withValues(alpha: 0.5),
              ),
              const SizedBox(width: AppSpacing.lg),
              Expanded(
                child: _Figure(
                  icon: Symbols.arrow_downward_rounded,
                  label: 'Expenses',
                  amount: financeMoneyLabel(total.expenseMinor, total.currency),
                  color: colors.onSurface,
                ),
              ),
            ],
          ),
          if (change case final change?) ...[
            const SizedBox(height: AppSpacing.md),
            _ChangeLine(change: change, month: month),
          ],
        ],
      ),
    );
  }
}

class _ChangeLine extends StatelessWidget {
  const _ChangeLine({required this.change, required this.month});

  final SpendingChange change;
  final DateTime month;

  @override
  Widget build(BuildContext context) {
    final status = AppStatusColors.of(context);
    final (icon, color) = switch (change.percent) {
      < 0 => (Symbols.trending_down_rounded, status.success),
      0 => (Symbols.trending_flat_rounded, status.neutral),
      _ => (Symbols.trending_up_rounded, status.warning),
    };
    return Row(
      children: [
        Icon(icon, size: AppSizes.iconSm, color: color),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: Text(
            financeChangeLabel(change, month),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}

/// Sum of each budget's remaining daily allowance.
class _SafeToSpendCard extends StatelessWidget {
  const _SafeToSpendCard({required this.perDayMinor, required this.currency});

  final int perDayMinor;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return AppSurface(
      key: ValueKey('finances-safe-to-spend-$currency'),
      tone: AppSurfaceTone.tonal,
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Remaining budget', style: theme.textTheme.labelMedium),
                Text.rich(
                  TextSpan(
                    text: financeMoneyLabel(perDayMinor, currency),
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                    children: [
                      TextSpan(
                        text: '/day',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          AppIconBadge(
            icon: Symbols.savings_rounded,
            size: AppSizes.minTapTarget,
            color: colors.primary,
          ),
        ],
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({
    required this.icon,
    required this.label,
    required this.amount,
    required this.color,
  });

  final IconData icon;
  final String label;
  final String amount;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: AppSizes.iconSm, color: color),
            const SizedBox(width: AppSpacing.xxs),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xxs),
        Text(
          amount,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

/// Centered quiet empty-state surface reused across Finances sections.
class FinanceSectionEmptyCard extends StatelessWidget {
  const FinanceSectionEmptyCard({
    super.key,
    required this.icon,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return AppSurface(
      tone: AppSurfaceTone.tonal,
      radius: AppRadius.lg,
      padding: EdgeInsetsDirectional.zero,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 112),
        child: Center(
          child: Padding(
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.lg,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(
                  child: Icon(icon, size: AppSizes.iconLg, color: color),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(color: color),
                ),
                if (action case final action?) ...[
                  const SizedBox(height: AppSpacing.xs),
                  action,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FinanceNotice extends StatelessWidget {
  const _FinanceNotice({super.key, required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: AppSizes.iconSm, color: colors.onSurfaceVariant),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
