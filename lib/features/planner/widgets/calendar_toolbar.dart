import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../providers/calendar_providers.dart';
import '../providers/planner_providers.dart';
import '../utils/calendar_layout.dart';

/// The month on screen with its arrows, the add button and the view switch.
class CalendarToolbar extends ConsumerWidget {
  const CalendarToolbar({super.key, required this.onAdd});

  final VoidCallback onAdd;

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
    final isAgenda = selection.view == CalendarView.agenda;
    final unit = selection.view == CalendarView.month ? 'month' : 'week';

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.lg,
        AppSpacing.xl,
        AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.sm,
        children: [
          Row(
            children: [
              // Keeps the height of the arrows, so the views do not jump.
              const SizedBox(height: AppSizes.minTapTarget),
              Expanded(
                child: isAgenda
                    ? Text(
                        'Upcoming',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.headlineSmall,
                      )
                    : Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          iconAlignment: IconAlignment.end,
                          icon: const Icon(Symbols.arrow_drop_down_rounded),
                          key: const ValueKey('calendar-pick-day'),
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.xs,
                            ),
                            foregroundColor: theme.colorScheme.onSurface,
                            textStyle: theme.textTheme.headlineSmall,
                          ),
                          onPressed: () => _pickDay(context, ref),
                          label: Text(
                            MaterialLocalizations.of(context)
                                .formatMonthYear(selection.day),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            semanticsLabel:
                                '${MaterialLocalizations.of(context).formatMonthYear(selection.day)}, choose a day',
                          ),
                        ),
                      ),
              ),
              if (!isAgenda) ...[
                IconButton(
                  key: const ValueKey('calendar-previous'),
                  tooltip: 'Previous $unit',
                  onPressed: () => controller.step(-1),
                  icon: const Icon(Symbols.chevron_left_rounded),
                ),
                IconButton(
                  key: const ValueKey('calendar-next'),
                  tooltip: 'Next $unit',
                  onPressed: () => controller.step(1),
                  icon: const Icon(Symbols.chevron_right_rounded),
                ),
              ],
            ],
          ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SegmentedButton<CalendarView>(
                  showSelectedIcon: false,
                  segments: [
                    for (final view in CalendarView.values)
                      ButtonSegment(
                        value: view,
                        label: Text(
                          view.label,
                          key: ValueKey('calendar-view-${view.name}'),
                        ),
                      ),
                  ],
                  selected: {selection.view},
                  onSelectionChanged: (views) => controller.show(views.single),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!isAgenda && selection.day != today)
                    TextButton(
                      key: const ValueKey('calendar-today'),
                      onPressed: () => controller.selectDay(today),
                      child: const Text('Today'),
                    ),
                  const SizedBox(width: AppSpacing.sm),
                  FilledButton.tonalIcon(
                    key: const ValueKey('planner-add'),
                    onPressed: onAdd,
                    icon: const Icon(Symbols.add_rounded),
                    label: Text(isAgenda ? 'Add' : 'Event'),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
