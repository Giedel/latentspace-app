import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/finance/finance_summary.dart';
import '../../../core/theme/app_tokens.dart';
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
  });

  final FinanceSummary summary;
  final DateTime month;

  @override
  Widget build(BuildContext context) {
    final hasTotals = summary.currencyTotals.isNotEmpty;
    return Column(
      key: const ValueKey('finances-summary'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(title: 'Summary'),
        if (!hasTotals)
          AppSurface(
            tone: AppSurfaceTone.tonal,
            child: Row(
              children: [
                Icon(
                  Symbols.receipt_long_rounded,
                  size: AppSizes.iconMd,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    'No activity in ${financeMonthLabel(month)}.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          )
        else
          for (final total in summary.currencyTotals) ...[
            _CurrencyCard(total: total),
            const SizedBox(height: AppSpacing.sm),
          ],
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
  const _CurrencyCard({required this.total});

  final CurrencySummary total;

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
