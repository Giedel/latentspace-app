import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/large_text.dart';
import '../../../shared/widgets/app_icon_badge.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../../shared/widgets/section_header.dart';
import '../models/finance_filter.dart';
import '../providers/finance_providers.dart';
import '../utils/finance_display.dart';
import 'finance_summary_section.dart';

/// Left inset of a row's text: row padding, badge width and badge gap.
const double _rowTextInset = AppSpacing.md + 36 + AppSpacing.md;

/// Transactions of the month, grouped by day and newest first.
///
/// Only the newest ones are shown until all are asked for or a filter is set,
/// so what follows them on the page stays in reach.
class FinanceTransactionSection extends ConsumerStatefulWidget {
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

  @override
  ConsumerState<FinanceTransactionSection> createState() =>
      _FinanceTransactionSectionState();
}

class _FinanceTransactionSectionState
    extends ConsumerState<FinanceTransactionSection> {
  static const _previewCount = 8;

  late final TextEditingController _search;
  bool _showsAll = false;

  @override
  void initState() {
    super.initState();
    _search = TextEditingController(
      text: ref.read(financeFilterProvider).query,
    );
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _clearFilter() {
    _search.clear();
    ref.read(financeFilterProvider.notifier).clear();
  }

  String? _categoryName(String? id) {
    if (id == null) return null;
    for (final category in widget.categories) {
      if (category.id == id) return category.name;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(financeFilterProvider);
    final matching = filter.apply(widget.transactions, widget.categories);
    final isCut =
        !_showsAll && !filter.isActive && matching.length > _previewCount;
    final shown = isCut ? matching.take(_previewCount).toList() : matching;
    final groups = <DateTime, List<FinanceTransaction>>{};
    for (final transaction in shown) {
      final day = financeDayOf(transaction.occurredAt);
      (groups[day] ??= []).add(transaction);
    }

    return Column(
      key: const ValueKey('finances-transactions-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(title: 'Transactions'),
        if (widget.truncated)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Text(
              'Only the newest transactions are listed. The summary still '
              'counts every transaction of the month.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (widget.transactions.isEmpty)
          FinanceSectionEmptyCard(
            icon: Symbols.receipt_long_rounded,
            message: 'No transactions this month.',
            action: TextButton(
              onPressed: widget.onAdd,
              child: const Text('Add transaction'),
            ),
          )
        else ...[
          _filters(filter),
          if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
              child: Column(
                children: [
                  const Text('No matching transactions.'),
                  TextButton(
                    onPressed: _clearFilter,
                    child: const Text('Clear filter'),
                  ),
                ],
              ),
            ),
          for (final group in groups.entries) ...[
            _DayHeader(label: financeDayLabel(group.key, now: widget.now)),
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
                      onTap: () => widget.onOpen(group.value[index]),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (isCut)
            TextButton(
              key: const ValueKey('finances-show-all'),
              onPressed: () => setState(() => _showsAll = true),
              child: Text('Show all ${matching.length}'),
            ),
        ],
      ],
    );
  }

  Widget _filters(FinanceFilter filter) {
    final controller = ref.read(financeFilterProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('finances-search'),
          controller: _search,
          onChanged: controller.search,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Search transactions',
            prefixIcon: const Icon(
              Symbols.search_rounded,
              size: AppSizes.iconSm,
            ),
            suffixIcon: filter.query.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    onPressed: () {
                      _search.clear();
                      controller.search('');
                    },
                    icon: const Icon(
                      Symbols.close_rounded,
                      size: AppSizes.iconSm,
                    ),
                  ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: 'all',
                    label: Text(
                      'All',
                      key: ValueKey('finances-filter-all'),
                    ),
                  ),
                  ButtonSegment(
                    value: 'expense',
                    label: Text(
                      'Expense',
                      key: ValueKey('finances-filter-expense'),
                    ),
                  ),
                  ButtonSegment(
                    value: 'income',
                    label: Text(
                      'Income',
                      key: ValueKey('finances-filter-income'),
                    ),
                  ),
                ],
                selected: {
                  if (filter.slice == null) filter.kind ?? 'all' else 'all',
                },
                onSelectionChanged: (next) {
                  final value = next.single;
                  controller.showKind(value == 'all' ? null : value);
                },
              ),
            ),
            if (filter.slice case final slice?)
              InputChip(
                key: const ValueKey('finances-filter-slice'),
                label: Text(slice.label),
                selected: true,
                showCheckmark: false,
                deleteButtonTooltipMessage: 'Remove filter',
                onDeleted: () => controller.showSlice(null),
              ),
          ],
        ),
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
