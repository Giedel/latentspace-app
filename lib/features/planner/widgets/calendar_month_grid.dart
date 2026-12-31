import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_category_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/event_colors.dart';
import '../providers/calendar_providers.dart';
import '../utils/calendar_layout.dart';
import '../utils/planner_display.dart';

/// Indefinitely vertically scrollable month calendar.
///
/// Uses a centered [CustomScrollView] so users can scroll seamlessly into both
/// past and future months without hitting a boundary.
class CalendarMonthGrid extends ConsumerStatefulWidget {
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

  @override
  ConsumerState<CalendarMonthGrid> createState() => _CalendarMonthGridState();
}

class _CalendarMonthGridState extends ConsumerState<CalendarMonthGrid> {
  static const Key _centerKey = ValueKey('calendar-month-center');
  late DateTime _anchorMonth;

  @override
  void initState() {
    super.initState();
    _anchorMonth = DateTime(
      widget.selection.day.year,
      widget.selection.day.month,
    );
  }

  @override
  void didUpdateWidget(covariant CalendarMonthGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldM = DateTime(oldWidget.selection.day.year, oldWidget.selection.day.month);
    final newM = DateTime(widget.selection.day.year, widget.selection.day.month);
    if (oldM != newM) {
      _anchorMonth = newM;
    }
  }

  DateTime _monthAt(int offset) =>
      DateTime(_anchorMonth.year, _anchorMonth.month + offset);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final firstWeekday = MaterialLocalizations.of(context).firstDayOfWeekIndex;
    final sampleWeeks = weeksOfMonth(_anchorMonth, firstWeekday);
    final bottomInset =
        AppSpacing.xxxl + AppSpacing.xl + MediaQuery.paddingOf(context).bottom;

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
                          plannerWeekday(addCalendarDays(sampleWeeks.first, i)),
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
            child: CustomScrollView(
              key: ValueKey('calendar-month-view-${_anchorMonth.year}-${_anchorMonth.month}'),
              center: _centerKey,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverList.builder(
                  itemBuilder: (context, index) {
                    final month = _monthAt(-(index + 1));
                    return _MonthSection(
                      month: month,
                      selection: widget.selection,
                      today: widget.today,
                      fallbackData: widget.data,
                      onOpenDay: widget.onOpenDay,
                    );
                  },
                ),
                SliverToBoxAdapter(
                  key: _centerKey,
                  child: _MonthSection(
                    month: _anchorMonth,
                    selection: widget.selection,
                    today: widget.today,
                    fallbackData: widget.data,
                    onOpenDay: widget.onOpenDay,
                    showHeader: false,
                  ),
                ),
                SliverList.builder(
                  itemBuilder: (context, index) {
                    final month = _monthAt(index + 1);
                    return _MonthSection(
                      month: month,
                      selection: widget.selection,
                      today: widget.today,
                      fallbackData: widget.data,
                      onOpenDay: widget.onOpenDay,
                    );
                  },
                ),
                SliverPadding(
                  padding: EdgeInsets.only(bottom: bottomInset),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthSection extends ConsumerWidget {
  const _MonthSection({
    required this.month,
    required this.selection,
    required this.today,
    required this.fallbackData,
    required this.onOpenDay,
    this.showHeader = true,
  });

  final DateTime month;
  final CalendarSelection selection;
  final DateTime today;
  final CalendarData fallbackData;
  final ValueChanged<DateTime> onOpenDay;
  final bool showHeader;

  static const double _barHeight = 20;
  static const double _numberHeight = 28;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final firstWeekday = MaterialLocalizations.of(context).firstDayOfWeekIndex;
    final weeks = weeksOfMonth(month, firstWeekday);
    final range = (
      from: DateTime(month.year, month.month, -5),
      to: DateTime(month.year, month.month + 1, 7),
    );
    final loadedData = ref.watch(calendarRangeDataProvider(range)).value;
    final data = loadedData ??
        (fallbackData.range == range ? fallbackData : CalendarData(const [], range: range));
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
    final weekHeight = numberHeight + 3 * barHeight;
    final rows = ((weekHeight - numberHeight) ~/ barHeight) - 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showHeader)
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              AppSpacing.xs,
              AppSpacing.lg,
              AppSpacing.xs,
              AppSpacing.xs,
            ),
            child: Text(
              MaterialLocalizations.of(context).formatMonthYear(month),
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
        for (final week in weeks)
          SizedBox(
            height: weekHeight,
            child: _week(
              context,
              data,
              week,
              layoutMonthWeek(items, week, maxRows: rows),
              barHeight: barHeight,
              numberHeight: numberHeight,
            ),
          ),
      ],
    );
  }

  Widget _week(
    BuildContext context,
    CalendarData data,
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
                  data,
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
    CalendarData data,
    DateTime day, {
    required int hidden,
    required double numberHeight,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isToday = day == today;
    final isSelected = day == selection.day;
    final isOtherMonth = day.month != month.month;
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
        key: isOtherMonth
            ? null
            : ValueKey('calendar-month-day-${day.month}-${day.day}'),
        onTap: () => onOpenDay(day),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: isSelected
                ? colors.primary.withValues(alpha: 0.06)
                : Colors.transparent,
            border: Border(
              top: BorderSide(
                color: colors.outlineVariant.withValues(alpha: 0.4),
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
                            ? colors.onSurfaceVariant.withValues(alpha: 0.45)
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
