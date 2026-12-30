import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../shared/event_colors.dart';
import '../providers/calendar_providers.dart';
import '../utils/calendar_layout.dart';
import '../utils/planner_display.dart';

/// Seven days to choose from. Dots show how much is on each day.
class CalendarWeekStrip extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final week = startOfWeek(
      selection.day,
      MaterialLocalizations.of(context).firstDayOfWeekIndex,
    );
    return Padding(
      // Seven touch targets just fit in the narrowest phones.
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < 7; i++)
            Expanded(child: _day(context, addCalendarDays(week, i))),
        ],
      ),
    );
  }

  Widget _day(BuildContext context, DateTime day) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isSelected = day == selection.day;
    final isToday = day == today;
    final items = data?.on(day, withTodos: selection.showsTodos) ?? const [];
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
      onTap: () => onSelect(day),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
        child: Material(
          color: isSelected ? colors.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadius.md),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey('calendar-day-${day.month}-${day.day}'),
            onTap: () => onSelect(day),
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
