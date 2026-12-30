import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_category_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/event_colors.dart';
import '../providers/calendar_providers.dart';
import '../utils/calendar_layout.dart';
import '../utils/planner_display.dart';

/// A month of days. Longer events are bars across the days they cover.
///
/// Bars are too small to tap on a phone, so a tap anywhere opens the day.
class CalendarMonthGrid extends StatelessWidget {
  const CalendarMonthGrid({
    super.key,
    required this.selection,
    required this.today,
    required this.data,
    required this.onOpenDay,
  });

  final CalendarSelection selection;
  final DateTime today;
  final CalendarData data;
  final ValueChanged<DateTime> onOpenDay;

  static const double _barHeight = 20;
  static const double _numberHeight = 28;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final firstWeekday = MaterialLocalizations.of(context).firstDayOfWeekIndex;
    final weeks = weeksOfMonth(selection.day, firstWeekday);
    final items = [
      for (final item in data.items)
        if (data.isShown(item, withTodos: selection.showsTodos)) item,
    ];
    final scale = (MediaQuery.textScalerOf(context).scale(100) / 100).clamp(
      1.0,
      2.0,
    );
    final barHeight = _barHeight * scale;
    final numberHeight = _numberHeight * scale;
    final bottomInset = AppSpacing.lg + MediaQuery.paddingOf(context).bottom;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: Column(
        children: [
          ExcludeSemantics(
            child: Row(
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.xs,
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          plannerWeekday(addCalendarDays(weeks.first, i)),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                // Two bars and "+2 more" always fit; a tall window has room
                // for more.
                final free =
                    (constraints.maxHeight - bottomInset) / weeks.length;
                final height = math.max(numberHeight + 3 * barHeight, free);
                final rows = (height - numberHeight) ~/ barHeight - 1;
                return ListView(
                  key: const ValueKey('calendar-month-view'),
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.only(bottom: bottomInset),
                  children: [
                    for (final week in weeks)
                      SizedBox(
                        height: height,
                        child: _week(
                          context,
                          week,
                          layoutMonthWeek(items, week, maxRows: rows),
                          barHeight: barHeight,
                          numberHeight: numberHeight,
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _week(
    BuildContext context,
    DateTime week,
    ({List<MonthBar> bars, List<int> hidden}) layout, {
    required double barHeight,
    required double numberHeight,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final dayWidth = constraints.maxWidth / 7;
        return Stack(
          children: [
            for (var i = 0; i < 7; i++)
              Positioned(
                left: dayWidth * i,
                width: dayWidth,
                top: 0,
                bottom: 0,
                child: _day(
                  context,
                  addCalendarDays(week, i),
                  hidden: layout.hidden[i],
                  numberHeight: numberHeight,
                ),
              ),
            for (final bar in layout.bars)
              Positioned(
                left: dayWidth * bar.column + (bar.startsBefore ? 0 : 2),
                width:
                    dayWidth * bar.days -
                    (bar.startsBefore ? 0 : 2) -
                    (bar.endsAfter ? 0 : 2),
                top: numberHeight + barHeight * bar.row,
                height: barHeight - AppSpacing.xxs,
                child: ExcludeSemantics(
                  child: IgnorePointer(child: _bar(context, bar)),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _bar(BuildContext context, MonthBar bar) {
    final theme = Theme.of(context);
    final color = eventColorOf(context, bar.item.color);
    const corner = Radius.circular(AppSpacing.xs);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          AppCategoryColors.tint(color),
          theme.colorScheme.surface,
        ),
        borderRadius: BorderRadius.horizontal(
          left: bar.startsBefore ? Radius.zero : corner,
          right: bar.endsAfter ? Radius.zero : corner,
        ),
      ),
      child: Row(
        children: [
          if (!bar.startsBefore)
            Container(
              width: AppSpacing.xxs,
              margin: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
              color: color,
            ),
          const SizedBox(width: AppSpacing.xxs),
          Expanded(
            child: Text(
              bar.item.title,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.fade,
              style: theme.textTheme.labelSmall,
            ),
          ),
        ],
      ),
    );
  }

  Widget _day(
    BuildContext context,
    DateTime day, {
    required int hidden,
    required double numberHeight,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isToday = day == today;
    final isSelected = day == selection.day;
    final isOtherMonth = day.month != selection.day.month;
    final count = data.on(day, withTodos: selection.showsTodos).length;

    return Semantics(
      button: true,
      selected: isSelected,
      excludeSemantics: true,
      label: [
        plannerDateLabel(day),
        if (isToday) 'today',
        itemCountLabel(count),
      ].join(', '),
      onTap: () => onOpenDay(day),
      child: InkWell(
        key: ValueKey('calendar-month-day-${day.month}-${day.day}'),
        onTap: () => onOpenDay(day),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: isSelected
                ? colors.primary.withValues(alpha: 0.06)
                : Colors.transparent,
            border: Border(
              top: BorderSide(
                color: colors.outlineVariant.withValues(alpha: 0.5),
              ),
            ),
          ),
          child: Column(
            children: [
              SizedBox(
                height: numberHeight,
                child: Center(
                  child: Container(
                    constraints: BoxConstraints(
                      minWidth: numberHeight - AppSpacing.xs,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.xs,
                      vertical: AppSpacing.xxs,
                    ),
                    decoration: isToday
                        ? BoxDecoration(
                            color: colors.primary,
                            borderRadius: BorderRadius.circular(AppRadius.pill),
                          )
                        : null,
                    child: Text(
                      '${day.day}',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: isToday
                            ? colors.onPrimary
                            : isOtherMonth
                            ? colors.onSurfaceVariant
                            : colors.onSurface,
                        fontWeight: isToday ? FontWeight.w700 : null,
                      ),
                    ),
                  ),
                ),
              ),
              const Spacer(),
              if (hidden > 0)
                Text(
                  '+$hidden',
                  maxLines: 1,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
