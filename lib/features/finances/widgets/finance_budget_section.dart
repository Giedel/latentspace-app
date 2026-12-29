import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/finance/finance_summary.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_icon_badge.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../../shared/widgets/section_header.dart';
import '../utils/finance_display.dart';

/// Monthly spending limits with their progress for the selected month.
///
/// Every figure comes from [BudgetProgress]: nothing is estimated, and a
/// budget whose category is no longer active says so instead of hiding.
class FinanceBudgetSection extends StatelessWidget {
  const FinanceBudgetSection({
    super.key,
    required this.progress,
    required this.onAdd,
    required this.onOpen,
  });

  final List<BudgetProgress> progress;
  final VoidCallback onAdd;
  final ValueChanged<BudgetProgress> onOpen;

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const ValueKey('finances-budget-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Budgets',
          actionLabel: 'Add budget',
          onAction: onAdd,
        ),
        if (progress.isEmpty)
          AppSurface(
            tone: AppSurfaceTone.tonal,
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Row(
              children: [
                Icon(
                  Symbols.savings_rounded,
                  size: AppSizes.iconMd,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    'No budgets yet. Set a monthly limit to watch spending '
                    'by category.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          for (final item in progress)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: _BudgetTile(progress: item, onTap: () => onOpen(item)),
            ),
      ],
    );
  }
}

class _BudgetTile extends StatelessWidget {
  const _BudgetTile({required this.progress, required this.onTap});

  final BudgetProgress progress;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final over = progress.isOverBudget;
    final categoryName = progress.categoryName ?? 'Category unavailable';

    return AppSurface(
      key: ValueKey('finance-budget-${progress.budgetId}'),
      tone: AppSurfaceTone.plain,
      border: true,
      radius: AppRadius.lg,
      padding: const EdgeInsets.all(AppSpacing.md),
      onTap: onTap,
      semanticLabel: 'Budget for $categoryName',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppIconBadge(
                icon: Symbols.savings_rounded,
                size: 36,
                iconSize: AppSizes.iconSm,
                color: over ? colors.error : colors.primary,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      categoryName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      '${financeMoneyLabel(progress.spentMinor, progress.currency)} '
                      'of ${financeMoneyLabel(progress.limitMinor, progress.currency)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              _PercentBadge(
                label: financeBudgetPercentLabel(progress),
                over: over,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            child: LinearProgressIndicator(
              value: financeBudgetProgressValue(progress),
              minHeight: 8,
              color: over ? colors.error : colors.primary,
              backgroundColor: colors.surfaceContainerHighest,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            financeBudgetRemainingLabel(progress),
            style: theme.textTheme.labelSmall?.copyWith(
              color: over ? colors.error : colors.onSurfaceVariant,
              fontWeight: over ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _PercentBadge extends StatelessWidget {
  const _PercentBadge({required this.label, required this.over});

  final String label;
  final bool over;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final color = over ? colors.error : colors.primary;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
