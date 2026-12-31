import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../shared/large_text.dart';
import '../providers/finance_providers.dart';
import '../utils/finance_display.dart';

/// Month switcher and the Finances page actions.
class FinanceMonthHeader extends ConsumerWidget {
  const FinanceMonthHeader({
    super.key,
    this.onAddTransaction,
    this.onManageCategories,
  });

  /// Null while the month is loading or failed, so the action is disabled.
  final VoidCallback? onAddTransaction;

  /// Null while the month is loading or failed, so the action is disabled.
  final VoidCallback? onManageCategories;

  Future<void> _pickMonth(
    BuildContext context,
    WidgetRef ref,
    DateTime month,
  ) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: month,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      initialDatePickerMode: DatePickerMode.year,
      helpText: 'Pick a month',
    );
    if (picked != null) {
      ref.read(financeSelectedMonthProvider.notifier).select(picked);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final month = ref.watch(financeSelectedMonthProvider);
    final selected = ref.read(financeSelectedMonthProvider.notifier);

    final compactAction =
        MediaQuery.sizeOf(context).width < AppBreakpoints.medium ||
        isLargeText(context);

    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        AppSpacing.sm,
        AppSpacing.md,
        AppSpacing.xl,
        AppSpacing.xs,
      ),
      child: Row(
        children: [
          IconButton(
            key: const ValueKey('finances-month-previous'),
            tooltip: 'Previous month',
            onPressed: selected.previous,
            icon: const Icon(Symbols.chevron_left_rounded),
          ),
          Expanded(
            child: Tooltip(
              message: 'Pick a month',
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadius.md),
                onTap: () => _pickMonth(context, ref, month),
                child: Container(
                  constraints: const BoxConstraints(
                    minHeight: AppSizes.minTapTarget,
                  ),
                  alignment: Alignment.center,
                  padding: const EdgeInsetsDirectional.symmetric(
                    horizontal: AppSpacing.xs,
                  ),
                  child: Text(
                    financeMonthLabel(month),
                    key: const ValueKey('finances-month-label'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            key: const ValueKey('finances-month-next'),
            tooltip: 'Next month',
            onPressed: selected.next,
            icon: const Icon(Symbols.chevron_right_rounded),
          ),
          IconButton(
            key: const ValueKey('finances-manage-categories'),
            tooltip: 'Manage categories',
            onPressed: onManageCategories,
            icon: const Icon(Symbols.category_rounded),
          ),
          const SizedBox(width: AppSpacing.xs),
          if (compactAction)
            IconButton.filledTonal(
              key: const ValueKey('finances-add-transaction'),
              tooltip: 'Add transaction',
              onPressed: onAddTransaction,
              icon: const Icon(Symbols.add_rounded),
            )
          else
            FilledButton.tonalIcon(
              key: const ValueKey('finances-add-transaction'),
              onPressed: onAddTransaction,
              icon: const Icon(Symbols.add_rounded),
              label: const Text('Transaction'),
            ),
        ],
      ),
    );
  }
}
