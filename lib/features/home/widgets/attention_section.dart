import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/application_knowledge/application_knowledge_models.dart';
import '../../../core/constants/app_strings.dart';
import '../../../core/database/app_database.dart';
import '../../../core/navigation/app_navigation_gateway.dart';
import '../../../core/scheduling/upcoming_agenda.dart';
import '../../../core/services/service_providers.dart';
import '../../../core/theme/app_status_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/app_haptics.dart';
import '../../../shared/friendly_time.dart';
import '../../../shared/widgets/app_icon_badge.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../finances/utils/finance_display.dart';
import '../../history/pages/task_detail_page.dart';
import '../../planner/models/planner_item.dart';
import '../../planner/providers/planner_providers.dart';
import '../../planner/utils/complete_todo.dart';
import '../../planner/utils/planner_display.dart';
import '../../todos/pages/todos_page.dart';
import '../../todos/providers/todos_providers.dart';
import '../providers/home_providers.dart';
import '../providers/today_focus_provider.dart';
import 'home_card.dart';

/// What was missed, is overdue, due now, starting soon, or stopped halfway.
///
/// Renders all items inside one grouped surface card with a warning-tinted
/// border and hairline dividers, or a green-tinted "All clear" banner when
/// nothing needs attention.
class AttentionSection extends ConsumerStatefulWidget {
  const AttentionSection({super.key});

  @override
  ConsumerState<AttentionSection> createState() => _AttentionSectionState();
}

class _AttentionSectionState extends ConsumerState<AttentionSection> {
  static const _shownCount = 5;
  static const _soonWindow = Duration(hours: 1);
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

  List<_AttentionRow> _buildRows(
    BuildContext context, {
    required PlannerAgendaData? agenda,
    required TodosData? todosData,
    required List<UpcomingItem> todayItems,
    required List<FinanceBill> dueBills,
    required List<FocusItem> tasks,
    required DateTime now,
  }) {
    final status = AppStatusColors.of(context);
    final colors = Theme.of(context).colorScheme;
    final use24HourFormat = MediaQuery.alwaysUse24HourFormatOf(context);
    String at(DateTime instant) =>
        plannerDateTimeLabel(instant, use24HourFormat: use24HourFormat);
    String timeOnly(DateTime instant) =>
        plannerTimeLabel(instant, use24HourFormat: use24HourFormat);
    final todayUtc = DateTime.utc(now.year, now.month, now.day);

    void openCalendar() => ref
        .read(appNavigationGatewayProvider)
        .openDestination(ApplicationDestinationId.calendar);

    void openFinances() => ref
        .read(appNavigationGatewayProvider)
        .openDestination(ApplicationDestinationId.finances);

    final soonEvents = [
      for (final item in todayItems)
        if (item.kind == UpcomingKind.event &&
            !item.allDay &&
            !item.at.isAfter(now.add(_soonWindow)))
          item,
    ];

    return [
      for (final item in agenda?.missedReminders ?? const <UpcomingItem>[])
        _AttentionRow(
          key: ValueKey('attention-${item.key}'),
          icon: Symbols.notifications_active_rounded,
          color: status.warning,
          title: item.title,
          details: 'Missed · ${at(item.at)}',
          onTap: openCalendar,
          onDone: () => _clearReminder(PlannerEntry.fromUpcoming(item)),
        ),
      for (final todo in agenda?.overdueTodos ?? const <TodoItem>[])
        _AttentionRow(
          key: ValueKey('attention-todo:${todo.id}'),
          icon: Symbols.event_busy_rounded,
          color: status.danger,
          title: todo.title,
          details: _overdueTodoDetails(todo, todosData, at),
          onTap: () => openTodosPage(context),
          onDone: () => completeTodoWithUndo(
            controller: ref.read(plannerControllerProvider),
            messenger: ScaffoldMessenger.of(context),
            id: todo.id,
            title: todo.title,
          ),
        ),
      for (final event in soonEvents)
        _AttentionRow(
          key: ValueKey('attention-${event.key}'),
          icon: Symbols.event_rounded,
          color: event.at.isAfter(now) ? colors.primary : status.warning,
          title: event.title,
          details: event.at.isAfter(now)
              ? 'Starting soon · ${timeOnly(event.at)}'
              : 'Happening now · ${timeOnly(event.at)}',
          onTap: openCalendar,
        ),
      for (final bill in dueBills)
        _AttentionRow(
          key: ValueKey('attention-bill:${bill.id}'),
          icon: Symbols.receipt_long_rounded,
          color: bill.nextDueOn.isBefore(todayUtc)
              ? status.danger
              : status.warning,
          title: bill.name,
          details:
              '${bill.nextDueOn.isBefore(todayUtc) ? 'Bill overdue' : 'Bill due today'} · '
              '${financeMoneyLabel(bill.amountMinor, bill.currency)}',
          onTap: openFinances,
        ),
      for (final item in tasks)
        _AttentionRow(
          key: ValueKey('today-focus-${item.taskId}'),
          icon: Symbols.error_outline_rounded,
          color: status.warning,
          title: item.title,
          details: '${item.kind.label} · ${friendlyTimestamp(item.timestamp)}',
          actionLabel: 'Review',
          onTap: () => Navigator.of(context).push(
            AppPageRoute<void>(
              destination: ApplicationDestinationId.taskDetail,
              taskId: item.taskId,
              builder: (_) => TaskDetailPage(taskId: item.taskId),
            ),
          ),
        ),
    ];
  }

  static String _overdueTodoDetails(
    TodoItem todo,
    TodosData? todosData,
    String Function(DateTime) at,
  ) {
    final listName = todosData?.listOf(todo)?.name;
    if (listName != null && listName.isNotEmpty) {
      return 'Overdue · $listName';
    }
    return todo.dueAt != null ? 'Overdue · ${at(todo.dueAt!)}' : 'Overdue';
  }

  @override
  Widget build(BuildContext context) {
    final agenda = ref.watch(plannerAgendaProvider);
    final tasks = ref.watch(todayFocusProvider);
    final today = ref.watch(homeTodayProvider);
    final bills = ref.watch(homeAttentionBillsProvider);
    final todosData = ref.watch(todosProvider).value;
    final now = ref.watch(plannerClockProvider)();
    final hasError =
        agenda.hasError || tasks.hasError || today.hasError || bills.hasError;
    final isLoading =
        !agenda.hasValue && !agenda.hasError ||
        !tasks.hasValue && !tasks.hasError;
    if (!hasError && isLoading) {
      return const AppSkeleton(
        label: 'Loading what needs attention',
        child: SkeletonTile(leading: true),
      );
    }

    final rows = _buildRows(
      context,
      agenda: agenda.value,
      todosData: todosData,
      todayItems: today.value ?? const <UpcomingItem>[],
      dueBills: bills.value ?? const <FinanceBill>[],
      tasks: tasks.value ?? const <FocusItem>[],
      now: now,
    );
    final shown = _showsAll ? rows : rows.take(_shownCount).toList();
    final status = AppStatusColors.of(context);
    final colors = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (rows.isNotEmpty) ...[
          _AttentionHeader(count: rows.length),
          const SizedBox(height: AppSpacing.sm),
          AppSurface(
            key: const ValueKey('attention-card'),
            tone: AppSurfaceTone.plain,
            radius: AppRadius.lg,
            padding: EdgeInsets.zero,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(AppRadius.lg),
                border: Border.all(
                  color: Color.lerp(
                    colors.outlineVariant,
                    status.warning,
                    0.26,
                  )!,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < shown.length; i++) ...[
                      if (i > 0)
                        Divider(
                          height: AppSizes.hairline,
                          thickness: AppSizes.hairline,
                          color: colors.outlineVariant.withValues(alpha: 0.45),
                        ),
                      shown[i],
                    ],
                    if (shown.length < rows.length) ...[
                      Divider(
                        height: AppSizes.hairline,
                        thickness: AppSizes.hairline,
                        color: colors.outlineVariant.withValues(alpha: 0.45),
                      ),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Padding(
                          padding: const EdgeInsetsDirectional.symmetric(
                            horizontal: AppSpacing.sm,
                            vertical: AppSpacing.xxs,
                          ),
                          child: TextButton(
                            key: const ValueKey('attention-show-all'),
                            onPressed: () => setState(() => _showsAll = true),
                            child: Text('Show all ${rows.length}'),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
        if (hasError)
          HomeCardError(
            what: 'Some of what may need attention',
            onRetry: () => ref
              ..invalidate(plannerAgendaProvider)
              ..invalidate(todayFocusProvider)
              ..invalidate(homeTodayProvider)
              ..invalidate(homeAttentionBillsProvider),
          )
        else if (rows.isEmpty)
          const _AllClearBanner(key: ValueKey('today-focus-empty')),
      ],
    );
  }
}

class _AttentionHeader extends StatelessWidget {
  const _AttentionHeader({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = AppStatusColors.of(context);
    return Row(
      children: [
        Flexible(
          child: Text(
            AppStrings.attentionTitle,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Semantics(
          label: '$count items need attention',
          excludeSemantics: true,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: status.warning.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(AppRadius.pill),
            ),
            child: Padding(
              padding: const EdgeInsetsDirectional.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xxs,
              ),
              child: Text(
                '$count',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: status.warning,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _AllClearBanner extends StatelessWidget {
  const _AllClearBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = AppStatusColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: status.success.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.md,
        ),
        child: Row(
          children: [
            ExcludeSemantics(
              child: Icon(
                Symbols.task_alt_rounded,
                size: AppSizes.iconMd,
                color: status.success,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                AppStrings.attentionEmpty,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: status.success,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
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
    this.actionLabel,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String details;
  final VoidCallback onTap;

  /// When non-null, renders a circular check button to settle the item.
  final VoidCallback? onDone;

  /// When non-null (and [onDone] is null), renders a tonal action button.
  final String? actionLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.sm,
        AppSpacing.sm,
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(AppRadius.sm),
              child: Padding(
                padding: const EdgeInsetsDirectional.symmetric(
                  vertical: AppSpacing.xxs,
                ),
                child: Row(
                  children: [
                    ExcludeSemantics(
                      child: AppIconBadge(
                        icon: icon,
                        size: 36,
                        iconSize: AppSizes.iconSm,
                        color: color,
                      ),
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
          const SizedBox(width: AppSpacing.xs),
          if (onDone case final onDone?)
            IconButton(
              tooltip: 'Mark "$title" done',
              style: IconButton.styleFrom(
                backgroundColor: colors.surfaceContainerHighest,
                minimumSize: const Size.square(AppSizes.minTapTarget),
              ),
              onPressed: onDone,
              icon: const Icon(Symbols.check_rounded, size: AppSizes.iconMd),
            )
          else if (actionLabel case final label?)
            FilledButton.tonal(
              onPressed: onTap,
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(0, AppSizes.minTapTarget),
              ),
              child: Text(label, semanticsLabel: '$label $title'),
            ),
        ],
      ),
    );
  }
}
