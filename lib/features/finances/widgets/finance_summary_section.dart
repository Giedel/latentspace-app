import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/finance/finance_insights.dart';
import '../../../core/finance/finance_summary.dart';
import '../../../core/theme/app_status_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_icon_badge.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../../shared/widgets/section_header.dart';
import '../utils/finance_display.dart';

/// Income, expense and net per currency for the selected month.
///
/// Currencies are never converted into each other, so each one gets its own
/// card and a notice explains why there is no single total. The
/// incomplete-data flags from [FinanceSummary] are shown as plain sentences.
class FinanceSummarySection extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final hasTotals = summary.currencyTotals.isNotEmpty;
    return Column(
      key: const ValueKey('finances-summary'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(title: 'Summary'),
        if (!hasTotals)
          FinanceSectionEmptyCard(
            icon: Symbols.receipt_long_rounded,
            message: 'No activity in ${financeMonthLabel(month)}.',
          )
        else
          for (final total in summary.currencyTotals) ...[
            _CurrencyCard(
              total: total,
              month: month,
              change: insights.of(total.currency)?.change,
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
        for (final item in insights.currencies)
          if (item.safeToSpend case final safe?)
            _SafeToSpendCard(safe: safe, currency: item.currency),
        if (summary.hasMultipleCurrencies) ...[
          const SizedBox(height: AppSpacing.xs),
          const _FinanceNotice(
            key: ValueKey('finances-multi-currency'),
            icon: Symbols.currency_exchange_rounded,
            message:
                'Amounts in different currencies are shown separately; there '
                'is no single total.',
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
      tone: AppSurfaceTone.raised,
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

/// What the budgets leave for each day until the month ends.
class _SafeToSpendCard extends StatelessWidget {
  const _SafeToSpendCard({required this.safe, required this.currency});

  final SafeToSpend safe;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final days = safe.daysLeft == 1 ? 'today' : 'for ${safe.daysLeft} days';
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: AppSurface(
        key: ValueKey('finances-safe-to-spend-$currency'),
        tone: AppSurfaceTone.tonal,
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Safe to spend today',
                    style: theme.textTheme.labelMedium,
                  ),
                  Text(
                    financeMoneyLabel(safe.perDayMinor, currency),
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    safe.leftMinor == 0
                        ? 'Your budgets are used up.'
                        : '${financeMoneyLabel(safe.leftMinor, currency)} '
                              'left in your budgets $days',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            AppIconBadge(
              icon: Symbols.savings_rounded,
              size: AppSizes.minTapTarget,
              color: theme.colorScheme.primary,
            ),
          ],
        ),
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

/// Centered bordered empty-state card reused across Finances sections.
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
      tone: AppSurfaceTone.plain,
      border: true,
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
