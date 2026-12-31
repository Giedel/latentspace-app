import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/scheduling/upcoming_agenda.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/load_error.dart';
import '../models/planner_item.dart';
import '../providers/calendar_providers.dart';
import '../providers/planner_providers.dart';
import '../utils/calendar_layout.dart';
import 'calendar_day_view.dart';
import 'calendar_month_grid.dart';
import 'calendar_week_strip.dart';

/// The timeline or the month, with its loading and error states.
class CalendarViewBody extends ConsumerWidget {
  const CalendarViewBody({
    super.key,
    required this.onOpen,
    required this.onOpenBill,
    required this.onComplete,
    required this.onCreateAt,
    this.onCreateRange,
    this.onReschedule,
  });

  final ValueChanged<PlannerEntry> onOpen;
  final ValueChanged<String> onOpenBill;
  final ValueChanged<PlannerEntry> onComplete;
  final ValueChanged<DateTime> onCreateAt;
  final void Function(DateTime start, DateTime end)? onCreateRange;
  final void Function(UpcomingItem item, DateTime start, DateTime end)?
      onReschedule;

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(calendarDataProvider);
    try {
      await ref.read(calendarDataProvider.future);
    } catch (_) {
      // The view shows its own safe error state.
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selection = ref.watch(calendarSelectionProvider);
    final controller = ref.read(calendarSelectionProvider.notifier);
    final clock = ref.watch(plannerClockProvider);
    final today = calendarDay(clock());
    final calendar = ref.watch(calendarDataProvider);
    const skeleton = SkeletonList(label: 'Loading calendar');

    final body = calendar.when(
      skipLoadingOnRefresh: true,
      skipLoadingOnReload: true,
      loading: () => skeleton,
      error: (_, _) => LoadError(
        title: 'Your calendar could not be loaded',
        message:
            'Something went wrong while reading your items. Nothing was '
            'changed.',
        onRetry: () => ref.invalidate(calendarDataProvider),
      ),
      data: (data) {
        // Days that are still being read must not look empty.
        if (data.range != selection.range) return skeleton;
        return RefreshIndicator(
          onRefresh: () => _refresh(ref),
          child: selection.view == CalendarView.month
              ? CalendarMonthGrid(
                  selection: selection,
                  today: today,
                  data: data,
                  onOpenDay: controller.openDay,
                )
              : CalendarDayView(
                  key: ValueKey(selection.day),
                  selection: selection,
                  clock: clock,
                  data: data,
                  onOpen: onOpen,
                  onOpenBill: onOpenBill,
                  onComplete: onComplete,
                  onCreateAt: onCreateAt,
                  onCreateRange: onCreateRange,
                  onToggleTodos: controller.toggleTodos,
                  onReschedule: onReschedule,
                ),
        );
      },
    );

    if (selection.view == CalendarView.month) return body;
    final data = calendar.value;
    return Column(
      children: [
        CalendarWeekStrip(
          selection: selection,
          today: today,
          data: data?.range == selection.range ? data : null,
          onSelect: controller.selectDay,
        ),
        const SizedBox(height: AppSpacing.sm),
        Expanded(child: body),
      ],
    );
  }
}
