import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/scheduling/upcoming_agenda.dart';
import '../../../core/theme/app_category_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/event_colors.dart';
import '../models/planner_item.dart';
import '../providers/calendar_providers.dart';
import '../utils/calendar_layout.dart';
import '../utils/planner_display.dart';
import 'calendar_timeline.dart';

/// One day: what covers it or is due on it, and below that its hours.
class CalendarDayView extends StatelessWidget {
  const CalendarDayView({
    super.key,
    required this.selection,
    required this.clock,
    required this.data,
    required this.onOpen,
    required this.onOpenBill,
    required this.onComplete,
    required this.onCreateAt,
    required this.onToggleTodos,
  });

  final CalendarSelection selection;
  final DateTime Function() clock;
  final CalendarData data;
  final ValueChanged<PlannerEntry> onOpen;
  final ValueChanged<String> onOpenBill;
  final ValueChanged<PlannerEntry> onComplete;
  final ValueChanged<DateTime> onCreateAt;
  final VoidCallback onToggleTodos;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final day = selection.day;
    final items = data.on(day, withTodos: selection.showsTodos);
    final timed = [
      for (final item in items)
        if (item.kind == UpcomingKind.event && !item.isLong) item,
    ];
    final lane = [
      for (final item in items)
        if (item.kind != UpcomingKind.event || item.isLong) item,
    ];

    return ListView(
      key: const ValueKey('calendar-day-view'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.sm,
        AppSpacing.xl,
        AppSpacing.xxxl + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.sm,
          children: [
            Semantics(
              header: true,
              child: Text.rich(
                TextSpan(
                  text: plannerDayLabel(day, now: clock()),
                  style: theme.textTheme.titleMedium,
                  children: [
                    TextSpan(
                      text: '  ${itemCountLabel(items.length)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            FilterChip(
              key: const ValueKey('calendar-show-todos'),
              label: const Text('To-dos'),
              tooltip: 'Show to-dos that are due',
              selected: selection.showsTodos,
              onSelected: (_) => onToggleTodos(),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        for (final item in lane)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            child: CalendarLaneRow(
              key: ValueKey('calendar-lane-${item.key}'),
              item: item,
              day: day,
              onTap: () => item.isBill
                  ? onOpenBill(item.sourceId)
                  : onOpen(PlannerEntry.fromUpcoming(item)),
              onComplete: item.kind == UpcomingKind.todo
                  ? () => onComplete(PlannerEntry.fromUpcoming(item))
                  : null,
            ),
          ),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Your day is wide open',
                  style: theme.textTheme.titleSmall,
                ),
                Text(
                  'Tap an hour to plan something.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: AppSpacing.sm),
        CalendarTimeline(
          day: day,
          clock: clock,
          events: timed,
          onOpen: (item) => onOpen(PlannerEntry.fromUpcoming(item)),
          onCreateAt: onCreateAt,
        ),
      ],
    );
  }
}

/// A whole-day event, bill, reminder or due to-do above the hours.
class CalendarLaneRow extends StatelessWidget {
  const CalendarLaneRow({
    super.key,
    required this.item,
    required this.day,
    required this.onTap,
    this.onComplete,
  });

  final UpcomingItem item;
  final DateTime day;
  final VoidCallback onTap;
  final VoidCallback? onComplete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final use24HourFormat = MediaQuery.alwaysUse24HourFormatOf(context);
    final time = plannerTimeLabel(item.at, use24HourFormat: use24HourFormat);
    final palette = AppCategoryColors.of(context);
    final (icon, color, detail) = switch (item.kind) {
      _ when item.isBill => (
        Symbols.receipt_long_rounded,
        palette.amber,
        'Bill due · ${item.subtitle}',
      ),
      UpcomingKind.event => (
        Symbols.date_range_rounded,
        eventColorOf(context, item.color),
        calendarSpanLabel(item, day),
      ),
      UpcomingKind.reminder => (
        Symbols.notifications_active_rounded,
        theme.colorScheme.tertiary,
        time,
      ),
      UpcomingKind.todo => (
        Symbols.checklist_rounded,
        palette.slate,
        'Due $time',
      ),
    };

    return Material(
      color: AppCategoryColors.tint(color),
      borderRadius: BorderRadius.circular(AppRadius.sm),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSizes.minTapTarget),
          child: Padding(
            padding: const EdgeInsets.only(right: AppSpacing.md),
            child: Row(
              children: [
                if (onComplete case final complete?)
                  Checkbox(
                    key: ValueKey('calendar-complete-${item.key}'),
                    value: false,
                    semanticLabel: 'Mark "${item.title}" done',
                    onChanged: (_) => complete(),
                  )
                else
                  SizedBox(
                    width: AppSizes.minTapTarget,
                    child: Icon(icon, size: AppSizes.iconMd, color: color),
                  ),
                Expanded(
                  flex: 3,
                  child: Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  flex: 2,
                  child: Text(
                    detail,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
