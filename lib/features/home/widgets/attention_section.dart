import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/application_knowledge/application_knowledge_models.dart';
import '../../../core/constants/app_strings.dart';
import '../../../core/navigation/app_navigation_gateway.dart';
import '../../../core/services/service_providers.dart';
import '../../../core/theme/app_status_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/app_haptics.dart';
import '../../../shared/friendly_time.dart';
import '../../../shared/widgets/app_icon_badge.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/section_header.dart';
import '../../history/pages/task_detail_page.dart';
import '../../planner/models/planner_item.dart';
import '../../planner/providers/planner_providers.dart';
import '../../planner/utils/complete_todo.dart';
import '../../planner/utils/planner_display.dart';
import '../../todos/pages/todos_page.dart';
import '../providers/today_focus_provider.dart';
import 'home_card.dart';

/// What was missed, is overdue or stopped halfway. Each row can be settled
/// here or opened. One quiet line stands for all of it when nothing is wrong.
class AttentionSection extends ConsumerStatefulWidget {
  const AttentionSection({super.key});

  @override
  ConsumerState<AttentionSection> createState() => _AttentionSectionState();
}

class _AttentionSectionState extends ConsumerState<AttentionSection> {
  static const _shownCount = 5;
  bool _showsAll = false;

  Future<void> _clearReminder(PlannerEntry entry) async {
    final messenger = ScaffoldMessenger.of(context);
    final controller = ref.read(plannerControllerProvider);
    final service = ref.read(schedulingServiceProvider);
    void show(String message, {SnackBarAction? action}) {
      if (!messenger.mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message), action: action));
    }

    try {
      await controller.delete(entry);
    } catch (_) {
      return show('The reminder could not be cleared. Nothing was changed.');
    }
    unawaited(AppHaptics.success());
    show(
      'Reminder cleared.',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () async {
          try {
            await service.restoreReminder(entry.sourceId);
          } catch (_) {
            show('The reminder could not be restored.');
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final agenda = ref.watch(plannerAgendaProvider);
    final tasks = ref.watch(todayFocusProvider);
    final hasError = agenda.hasError || tasks.hasError;
    if (!hasError && (!agenda.hasValue || !tasks.hasValue)) {
      return const AppSkeleton(
        label: 'Loading what needs attention',
        child: SkeletonTile(leading: true),
      );
    }

    final status = AppStatusColors.of(context);
    final use24HourFormat = MediaQuery.alwaysUse24HourFormatOf(context);
    String at(DateTime instant) =>
        plannerDateTimeLabel(instant, use24HourFormat: use24HourFormat);
    final rows = [
      for (final item in agenda.value?.missedReminders ?? const [])
        _AttentionRow(
          key: ValueKey('attention-${item.key}'),
          icon: Symbols.notifications_active_rounded,
          color: status.warning,
          title: item.title,
          details: 'Missed · ${at(item.at)}',
          onTap: () => ref
              .read(appNavigationGatewayProvider)
              .openDestination(ApplicationDestinationId.calendar),
          onDone: () => _clearReminder(PlannerEntry.fromUpcoming(item)),
        ),
      for (final todo in agenda.value?.overdueTodos ?? const [])
        _AttentionRow(
          key: ValueKey('attention-todo:${todo.id}'),
          icon: Symbols.event_busy_rounded,
          color: status.danger,
          title: todo.title,
          details: 'Overdue · ${at(todo.dueAt!)}',
          onTap: () => openTodosPage(context),
          onDone: () => completeTodoWithUndo(
            controller: ref.read(plannerControllerProvider),
            messenger: ScaffoldMessenger.of(context),
            id: todo.id,
            title: todo.title,
          ),
        ),
      for (final item in tasks.value ?? const <FocusItem>[])
        _AttentionRow(
          key: ValueKey('today-focus-${item.taskId}'),
          icon: Symbols.error_outline_rounded,
          color: status.warning,
          title: item.title,
          details: '${item.kind.label} · ${friendlyTimestamp(item.timestamp)}',
          onTap: () => Navigator.of(context).push(
            AppPageRoute<void>(
              destination: ApplicationDestinationId.taskDetail,
              taskId: item.taskId,
              builder: (_) => TaskDetailPage(taskId: item.taskId),
            ),
          ),
        ),
    ];
    final shown = _showsAll ? rows : rows.take(_shownCount).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (rows.isNotEmpty)
          SectionHeader(title: '${AppStrings.attentionTitle} (${rows.length})'),
        ...shown,
        if (shown.length < rows.length)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const ValueKey('attention-show-all'),
              onPressed: () => setState(() => _showsAll = true),
              child: Text('Show all ${rows.length}'),
            ),
          ),
        if (hasError)
          HomeCardError(
            what: 'Some of what may need attention',
            onRetry: () => ref
              ..invalidate(plannerAgendaProvider)
              ..invalidate(todayFocusProvider),
          )
        else if (rows.isEmpty)
          const HomeCardMessage(
            key: ValueKey('today-focus-empty'),
            icon: Symbols.task_alt_rounded,
            text: AppStrings.attentionEmpty,
          ),
      ],
    );
  }
}

class _AttentionRow extends StatelessWidget {
  const _AttentionRow({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.details,
    required this.onTap,
    this.onDone,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String details;
  final VoidCallback onTap;

  /// Null when it has to be looked at first.
  final VoidCallback? onDone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      children: [
        Expanded(
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(AppRadius.md),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xs,
                  vertical: AppSpacing.sm,
                ),
                child: Row(
                  children: [
                    AppIconBadge(
                      icon: icon,
                      size: 36,
                      iconSize: AppSizes.iconSm,
                      color: color,
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: AppSpacing.xxs),
                          Text(
                            details,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSurfaceVariant,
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
        if (onDone case final onDone?)
          IconButton(
            tooltip: 'Mark "$title" done',
            onPressed: onDone,
            icon: const Icon(Symbols.check_rounded),
          )
        else
          TextButton(
            onPressed: onTap,
            child: Text('Review', semanticsLabel: 'Review $title'),
          ),
      ],
    );
  }
}
