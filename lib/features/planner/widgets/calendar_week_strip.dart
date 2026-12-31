import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../shared/event_colors.dart';
import '../providers/calendar_providers.dart';
import '../utils/calendar_layout.dart';
import '../utils/planner_display.dart';

/// Indefinitely swipable seven-day week strip. Dots show items on each day.
class CalendarWeekStrip extends StatefulWidget {
  const CalendarWeekStrip({
    super.key,
    required this.selection,
    required this.today,
    required this.data,
    required this.onSelect,
  });

  final CalendarSelection selection;
  final DateTime today;

  /// Null while it is loading.
  final CalendarData? data;
  final ValueChanged<DateTime> onSelect;

  @override
  State<CalendarWeekStrip> createState() => _CalendarWeekStripState();
}

class _CalendarWeekStripState extends State<CalendarWeekStrip> {
  static const int _anchorPage = 10000;
  late final PageController _pageController;

  /// A day in the week of [_anchorPage]. Which day starts that week depends on
  /// the locale, so it is worked out later.
  late final DateTime _anchorDay;
  bool _isSyncingFromSelection = false;

  @override
  void initState() {
    super.initState();
    _anchorDay = widget.selection.day;
    _pageController = PageController(initialPage: _anchorPage);
  }

  @override
  void didUpdateWidget(covariant CalendarWeekStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selection.day != widget.selection.day) {
      final firstWeekday = MaterialLocalizations.of(context)
          .firstDayOfWeekIndex;
      final anchor = startOfWeek(_anchorDay, firstWeekday);
      final target = startOfWeek(widget.selection.day, firstWeekday);
      final weekOffset = (target.difference(anchor).inDays / 7).round();
      final targetPage = _anchorPage + weekOffset;
      if (_pageController.hasClients &&
          _pageController.page?.round() != targetPage) {
        _isSyncingFromSelection = true;
        _pageController
            .animateToPage(
              targetPage,
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : AppMotion.fast,
              curve: AppMotion.standard,
            )
            .whenComplete(() => _isSyncingFromSelection = false);
      }
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final firstWeekday = MaterialLocalizations.of(context).firstDayOfWeekIndex;
    final anchor = startOfWeek(_anchorDay, firstWeekday);

    final scale = (MediaQuery.textScalerOf(context).scale(100) / 100).clamp(
      1.0,
      2.0,
    );

    return SizedBox(
      height: 76 * scale,
      child: PageView.builder(
        key: const ValueKey('calendar-week-strip-pager'),
        controller: _pageController,
        onPageChanged: (page) {
          if (_isSyncingFromSelection) return;
          final currentWeek = startOfWeek(widget.selection.day, firstWeekday);
          final weekdayOffset = widget.selection.day
              .difference(currentWeek)
              .inDays;
          final targetWeek = addCalendarDays(anchor, (page - _anchorPage) * 7);
          final nextDay = addCalendarDays(targetWeek, weekdayOffset);
          if (nextDay != widget.selection.day) {
            widget.onSelect(nextDay);
          }
        },
        itemBuilder: (context, index) {
          final weekStart = addCalendarDays(anchor, (index - _anchorPage) * 7);
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(child: _day(context, addCalendarDays(weekStart, i))),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _day(BuildContext context, DateTime day) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isSelected = day == widget.selection.day;
    final isToday = day == widget.today;
    final items =
        widget.data?.on(day, withTodos: widget.selection.showsTodos) ??
        const [];
    final foreground = isSelected
        ? colors.onPrimary
        : isToday
        ? colors.primary
        : colors.onSurface;
    return Semantics(
      button: true,
      selected: isSelected,
      excludeSemantics: true,
      label: [
        plannerDateLabel(day),
        if (isToday) 'today',
        itemCountLabel(items.length),
      ].join(', '),
      onTap: () => widget.onSelect(day),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
        child: Material(
          color: isSelected ? colors.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadius.md),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey('calendar-day-${day.month}-${day.day}'),
            onTap: () => widget.onSelect(day),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppSizes.minTapTarget,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: AppSpacing.xxs,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        plannerWeekday(day),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: isSelected
                              ? foreground
                              : colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${day.day}',
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: foreground,
                          fontWeight: isToday || isSelected
                              ? FontWeight.w700
                              : null,
                        ),
                      ),
                    ),
                    SizedBox(
                      height: AppSpacing.xs,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: AppSpacing.xxs,
                        children: [
                          for (final item in items.take(3))
                            DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isSelected
                                    ? foreground
                                    : eventColorOf(context, item.color),
                              ),
                              child: const SizedBox.square(
                                dimension: AppSpacing.xs,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
