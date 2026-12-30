import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/scheduling/upcoming_agenda.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/load_error.dart';
import '../../../shared/widgets/section_header.dart';
import '../models/planner_item.dart';
import '../providers/planner_providers.dart';
import 'planner_item_tile.dart';

/// The next reminders, beside the calendar on wide windows.
class CalendarReminderPanel extends ConsumerWidget {
  const CalendarReminderPanel({
    super.key,
    required this.onOpen,
    required this.onDelete,
  });

  final ValueChanged<PlannerEntry> onOpen;
  final ValueChanged<PlannerEntry> onDelete;

  static const _maxShown = 8;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(plannerAgendaProvider)
        .when(
          skipLoadingOnRefresh: true,
          skipLoadingOnReload: true,
          loading: () => const AppSkeleton(
            label: 'Loading reminders',
            child: SkeletonTile(),
          ),
          error: (_, _) => LoadError(
            title: 'Reminders are not available',
            message: 'Nothing was changed. Try loading them again.',
            onRetry: () => ref.invalidate(plannerAgendaProvider),
          ),
          data: (data) {
            final reminders = [
              ...data.missedReminders,
              for (final item in data.upcoming)
                if (item.kind == UpcomingKind.reminder) item,
            ];
            if (reminders.isEmpty) {
              return const EmptyState(
                icon: Symbols.notifications_active_rounded,
                title: 'No reminders coming up',
                message: 'Reminders you add appear here.',
              );
            }
            return Padding(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppSpacing.sm,
                children: [
                  const SectionHeader(title: 'Reminders'),
                  for (final item in reminders.take(_maxShown))
                    PlannerItemTile(
                      entry: PlannerEntry.fromUpcoming(item),
                      showDay: true,
                      onTap: () => onOpen(PlannerEntry.fromUpcoming(item)),
                      onDelete: () => onDelete(PlannerEntry.fromUpcoming(item)),
                    ),
                ],
              ),
            );
          },
        );
  }
}
