import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_segmented_tabs.dart';
import '../providers/calendar_providers.dart';
import '../providers/planner_providers.dart';
import '../utils/calendar_layout.dart';

/// Centered month/date navigation matching Finances, plus segmented view tabs.
class CalendarToolbar extends ConsumerWidget {
  const CalendarToolbar({super.key});

  Future<void> _pickDay(BuildContext context, WidgetRef ref) async {
    final day = await showDatePicker(
      context: context,
      initialDate: ref.read(calendarSelectionProvider).day,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (day == null || !context.mounted) return;
    ref.read(calendarSelectionProvider.notifier).selectDay(day);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final selection = ref.watch(calendarSelectionProvider);
    final controller = ref.read(calendarSelectionProvider.notifier);
    final today = calendarDay(ref.watch(plannerClockProvider)());
    final unit = selection.view == CalendarView.month ? 'month' : 'week';
    final monthLabel = MaterialLocalizations.of(
      context,
    ).formatMonthYear(selection.day);

    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        AppSpacing.sm,
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.sm,
        children: [
          Row(
            children: [
              IconButton(
                key: const ValueKey('calendar-previous'),
                tooltip: 'Previous $unit',
                onPressed: () => controller.step(-1),
                icon: const Icon(Symbols.chevron_left_rounded),
              ),
              Expanded(
                child: Tooltip(
                  message: 'Choose a day',
                  child: InkWell(
                    key: const ValueKey('calendar-pick-day'),
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    onTap: () => _pickDay(context, ref),
                    child: Container(
                      constraints: const BoxConstraints(
                        minHeight: AppSizes.minTapTarget,
                      ),
                      alignment: Alignment.center,
                      padding: const EdgeInsetsDirectional.symmetric(
                        horizontal: AppSpacing.xs,
                      ),
                      child: Text(
                        monthLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        semanticsLabel: '$monthLabel, choose a day',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('calendar-next'),
                tooltip: 'Next $unit',
                onPressed: () => controller.step(1),
                icon: const Icon(Symbols.chevron_right_rounded),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: AppSpacing.lg,
            ),
            child: Row(
              children: [
                Expanded(
                  child: AppSegmentedTabs<CalendarView>(
                    expanded: true,
                    segments: [
                      for (final view in CalendarView.values)
                        AppTabSegment(
                          value: view,
                          label: view.label,
                          key: ValueKey('calendar-view-${view.name}'),
                        ),
                    ],
                    selected: selection.view,
                    onSelected: controller.show,
                  ),
                ),
                if (selection.day != today) ...[
                  const SizedBox(width: AppSpacing.sm),
                  TextButton(
                    key: const ValueKey('calendar-today'),
                    onPressed: () => controller.selectDay(today),
                    child: const Text('Today'),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
