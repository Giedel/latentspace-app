import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/finance/bill_schedule.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/large_text.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../../shared/widgets/section_header.dart';
import '../../../shared/widgets/status_chip.dart';
import '../utils/finance_display.dart';
import 'finance_meter.dart';

/// Bills that come back, with the next date of each.
class FinanceBillSection extends StatelessWidget {
  const FinanceBillSection({
    super.key,
    required this.bills,
    required this.now,
    required this.onAdd,
    required this.onOpen,
    required this.onPay,
  });

  final List<FinanceBill> bills;
  final DateTime now;
  final VoidCallback onAdd;
  final ValueChanged<FinanceBill> onOpen;
  final ValueChanged<FinanceBill> onPay;

  @override
  Widget build(BuildContext context) => _PlanSection(
    key: const ValueKey('finances-bills-section'),
    title: 'Recurring bills',
    actionLabel: 'Add bill',
    onAdd: onAdd,
    emptyIcon: Symbols.event_repeat_rounded,
    emptyMessage:
        'No bills yet. Add rent or a subscription to see what is due.',
    tiles: [for (final bill in bills) _tile(context, bill)],
  );

  Widget _tile(BuildContext context, FinanceBill bill) {
    final frequency = BillFrequency.tryParse(bill.frequency);
    final due = 'Due ${financeDayLabel(bill.nextDueOn, now: now)}';
    final details = [
      due,
      if (frequency != null) financeFrequencyLabel(frequency),
      if (bill.showOnCalendar) 'In Calendar',
    ].join(' · ');
    final amount = financeMoneyLabel(bill.amountMinor, bill.currency);
    final isOverdue = financeDayOf(bill.nextDueOn).isBefore(financeDayOf(now));
    return _PlanTile(
      key: ValueKey('finance-bill-${bill.id}'),
      name: bill.name,
      value: amount,
      semanticLabel:
          'Bill: ${bill.name}, $amount, ${isOverdue ? 'overdue, ' : ''}'
          '$details',
      onTap: () => onOpen(bill),
      action: TextButton(
        key: ValueKey('finance-bill-pay-${bill.id}'),
        onPressed: () => onPay(bill),
        child: Text('Mark paid', semanticsLabel: 'Mark ${bill.name} paid'),
      ),
      details: [
        _details(context, details),
        if (isOverdue) ...[
          const SizedBox(height: AppSpacing.xs),
          StatusChip(
            label: 'Overdue',
            color: Theme.of(context).colorScheme.error,
          ),
        ],
      ],
    );
  }
}

/// Savings goals with how much of each is reached.
class FinanceGoalSection extends StatelessWidget {
  const FinanceGoalSection({
    super.key,
    required this.goals,
    required this.onAdd,
    required this.onOpen,
    required this.onChangeSaved,
  });

  final List<FinanceGoal> goals;
  final VoidCallback onAdd;
  final ValueChanged<FinanceGoal> onOpen;
  final ValueChanged<FinanceGoal> onChangeSaved;

  @override
  Widget build(BuildContext context) => _PlanSection(
    key: const ValueKey('finances-goals-section'),
    title: 'Savings goals',
    actionLabel: 'Add goal',
    onAdd: onAdd,
    emptyIcon: Symbols.flag_rounded,
    emptyMessage: 'No goals yet. Set an amount to save for and follow it here.',
    tiles: [for (final goal in goals) _tile(context, goal)],
  );

  Widget _tile(BuildContext context, FinanceGoal goal) {
    final progress = goal.savedMinor / goal.targetMinor;
    final isReached = goal.savedMinor >= goal.targetMinor;
    // Rounded down, so 100% always means that it is reached.
    final percent = isReached ? 'Reached' : '${(progress * 100).floor()}%';
    final details = [
      '${financeMoneyLabel(goal.savedMinor, goal.currency)} of '
          '${financeMoneyLabel(goal.targetMinor, goal.currency)}',
      if (goal.targetDate case final date?) 'by ${financeDateLabel(date)}',
    ].join(' · ');
    return _PlanTile(
      key: ValueKey('finance-goal-${goal.id}'),
      name: goal.name,
      value: percent,
      semanticLabel: 'Savings goal: ${goal.name}, $percent, $details',
      onTap: () => onOpen(goal),
      action: TextButton(
        key: ValueKey('finance-goal-add-${goal.id}'),
        onPressed: () => onChangeSaved(goal),
        child: Text('Add money', semanticsLabel: 'Add money to ${goal.name}'),
      ),
      meter: FinanceMeter(
        value: progress.clamp(0.0, 1.0),
        color: Theme.of(context).colorScheme.primary,
      ),
      details: [_details(context, details)],
    );
  }
}

Widget _details(BuildContext context, String text) => Text(
  text,
  style: Theme.of(context).textTheme.labelSmall
      ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
);

class _PlanSection extends StatelessWidget {
  const _PlanSection({
    super.key,
    required this.title,
    required this.actionLabel,
    required this.onAdd,
    required this.emptyIcon,
    required this.emptyMessage,
    required this.tiles,
  });

  final String title;
  final String actionLabel;
  final VoidCallback onAdd;
  final IconData emptyIcon;
  final String emptyMessage;
  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(title: title, actionLabel: actionLabel, onAction: onAdd),
        if (tiles.isEmpty)
          AppSurface(
            tone: AppSurfaceTone.tonal,
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Row(
              children: [
                Icon(
                  emptyIcon,
                  size: AppSizes.iconMd,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    emptyMessage,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: colors.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ),
        for (final tile in tiles)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: tile,
          ),
      ],
    );
  }
}

class _PlanTile extends StatelessWidget {
  const _PlanTile({
    super.key,
    required this.name,
    required this.value,
    required this.semanticLabel,
    required this.onTap,
    required this.action,
    this.meter,
    required this.details,
  });

  final String name;
  final String value;
  final String semanticLabel;
  final VoidCallback onTap;
  final Widget action;
  final Widget? meter;
  final List<Widget> details;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppSurface(
      tone: AppSurfaceTone.plain,
      border: true,
      radius: AppRadius.lg,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.md,
        AppSpacing.md,
        AppSpacing.xs,
      ),
      onTap: onTap,
      semanticLabel: semanticLabel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Wraps, so with large text the amount moves below the name.
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: AppSpacing.sm,
              children: [
                Text(name, style: theme.textTheme.titleSmall),
                Text(value, style: theme.textTheme.titleSmall),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          ?meter,
          if (isLargeText(context)) ...[
            ...details,
            Align(alignment: Alignment.centerRight, child: action),
          ] else
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: details,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                action,
              ],
            ),
        ],
      ),
    );
  }
}
