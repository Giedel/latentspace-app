import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/large_text.dart';
import '../../../shared/widgets/app_icon_badge.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../../shared/widgets/section_header.dart';
import '../utils/finance_display.dart';

/// Left inset of a row's text: row padding, badge width and badge gap.
const double _rowTextInset = AppSpacing.md + 36 + AppSpacing.md;

/// Transactions of the month, grouped by day and newest first.
class FinanceTransactionSection extends StatelessWidget {
  const FinanceTransactionSection({
    super.key,
    required this.transactions,
    required this.categories,
    required this.now,
    required this.onAdd,
    required this.onOpen,
    this.truncated = false,
  });

  final List<FinanceTransaction> transactions;

  /// Active categories, used to name each transaction's category.
  final List<FinanceCategory> categories;

  final DateTime now;
  final VoidCallback onAdd;
  final ValueChanged<FinanceTransaction> onOpen;

  /// Whether older transactions of the month are not listed.
  final bool truncated;

  String? _categoryName(String? id) {
    if (id == null) return null;
    for (final category in categories) {
      if (category.id == id) return category.name;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final groups = <DateTime, List<FinanceTransaction>>{};
    for (final transaction in transactions) {
      final day = financeDayOf(transaction.occurredAt);
      (groups[day] ??= []).add(transaction);
    }

    return Column(
      key: const ValueKey('finances-transactions-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(title: 'Transactions'),
        if (truncated)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Text(
              'Only the newest transactions are listed. The summary still '
              'counts every transaction of the month.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (transactions.isEmpty)
          AppSurface(
            tone: AppSurfaceTone.tonal,
            padding: const EdgeInsets.all(AppSpacing.md),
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
                    'No transactions this month.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                TextButton(onPressed: onAdd, child: const Text('Add')),
              ],
            ),
          )
        else
          for (final group in groups.entries) ...[
            _DayHeader(label: financeDayLabel(group.key, now: now)),
            AppSurface(
              tone: AppSurfaceTone.plain,
              border: true,
              radius: AppRadius.lg,
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Column(
                children: [
                  for (var index = 0; index < group.value.length; index++) ...[
                    if (index > 0)
                      Divider(
                        height: AppSizes.hairline,
                        thickness: AppSizes.hairline,
                        indent: _rowTextInset,
                        color: Theme.of(context).colorScheme.outlineVariant
                            .withValues(alpha: 0.4),
                      ),
                    _TransactionRow(
                      transaction: group.value[index],
                      categoryName: _categoryName(
                        group.value[index].categoryId,
                      ),
                      onTap: () => onOpen(group.value[index]),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
      ],
    );
  }
}

class _TransactionRow extends StatelessWidget {
  const _TransactionRow({
    required this.transaction,
    required this.categoryName,
    required this.onTap,
  });

  final FinanceTransaction transaction;
  final String? categoryName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isIncome = transaction.kind == 'income';
    final note = transaction.note.trim();
    final title = note.isNotEmpty
        ? note
        : categoryName ?? (isIncome ? 'Income' : 'Expense');
    final kindLabel = isIncome ? 'Income' : 'Expense';
    final subtitle = categoryName == null
        ? '$kindLabel · Uncategorized'
        : '$kindLabel · $categoryName';
    final amountColor = isIncome ? colors.primary : colors.onSurface;
    final amount = Text(
      financeSignedAmount(
        kind: transaction.kind,
        amountMinor: transaction.amountMinor,
        currency: transaction.currency,
      ),
      style: theme.textTheme.titleSmall?.copyWith(
        color: amountColor,
        fontWeight: FontWeight.w700,
      ),
    );

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey('finance-transaction-${transaction.id}'),
        onTap: onTap,
        hoverColor: colors.primary.withValues(alpha: 0.04),
        focusColor: colors.primary.withValues(alpha: 0.08),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          child: Row(
            children: [
              AppIconBadge(
                icon: isIncome
                    ? Symbols.arrow_upward_rounded
                    : Symbols.arrow_downward_rounded,
                size: 36,
                iconSize: AppSizes.iconSm,
                color: isIncome ? colors.primary : colors.onSurfaceVariant,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    // An amount is never cut off, so it gets its own line.
                    if (isLargeText(context)) amount,
                  ],
                ),
              ),
              if (!isLargeText(context)) ...[
                const SizedBox(width: AppSpacing.sm),
                amount,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DayHeader extends StatelessWidget {
  const _DayHeader({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xs,
        AppSpacing.sm,
        AppSpacing.xs,
        AppSpacing.sm,
      ),
      child: Text(
        label,
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
