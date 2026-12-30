import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/application_knowledge/application_knowledge_models.dart';
import '../../../core/database/app_database.dart';
import '../../../core/navigation/app_navigation_gateway.dart';
import '../../../core/scheduling/upcoming_agenda.dart';
import '../../../core/theme/app_category_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/event_colors.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../planner/providers/planner_providers.dart';
import '../../planner/utils/complete_todo.dart';
import '../../planner/utils/planner_display.dart';
import '../../todos/pages/todos_page.dart';
import '../../todos/providers/todos_providers.dart';
import '../../todos/widgets/todo_tile.dart';
import '../providers/home_providers.dart';
import 'home_card.dart';

const _shownItems = 4;

/// What is still to come today.
class HomeTodayCard extends ConsumerWidget {
  const HomeTodayCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void open() => ref
        .read(appNavigationGatewayProvider)
        .openDestination(ApplicationDestinationId.calendar);

    return HomeCard(
      key: const ValueKey('home-today'),
      icon: Symbols.calendar_month_rounded,
      color: Theme.of(context).colorScheme.primary,
      title: 'Today',
      onOpen: open,
      child: ref
          .watch(homeTodayProvider)
          .when(
            skipLoadingOnRefresh: true,
            skipLoadingOnReload: true,
            loading: () => const AppSkeleton(
              label: 'Loading today',
              child: SkeletonTile(),
            ),
            error: (_, _) => HomeCardError(
              what: 'Your day',
              onRetry: () => ref.invalidate(homeTodayProvider),
            ),
            data: (items) => items.isEmpty
                ? const HomeCardMessage(
                    icon: Symbols.event_available_rounded,
                    text: 'Nothing more today.',
                  )
                : Column(
                    children: [
                      for (final item in items.take(_shownItems))
                        _ItemRow(item: item, onTap: open),
                      if (items.length > _shownItems)
                        _MoreLine(count: items.length - _shownItems),
                    ],
                  ),
          ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item, required this.onTap});

  final UpcomingItem item;
  final VoidCallback onTap;

  static const double _dot = 8;

  @override
  Widget build(BuildContext context) {
    final isReminder = item.kind == UpcomingKind.reminder;
    final details = [
      item.allDay
          ? 'All day'
          : plannerTimeRangeLabel(
              item.at,
              item.endAt,
              use24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
            ),
      if (isReminder) 'Reminder',
      ?item.location,
      if (item.isRecurring) 'Repeats',
    ].join(' · ');
    return InkWell(
      key: ValueKey('home-today-${item.key}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.xs),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSizes.minTapTarget),
        child: Row(
          children: [
            SizedBox(
              width: AppSizes.iconMd,
              child: Center(
                child: isReminder
                    ? Icon(
                        Symbols.notifications_rounded,
                        size: AppSizes.iconSm,
                        color: AppCategoryColors.of(context).amber,
                      )
                    : Container(
                        width: _dot,
                        height: _dot,
                        decoration: BoxDecoration(
                          color: eventColorOf(context, item.color),
                          shape: BoxShape.circle,
                        ),
                      ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(child: _TitleAndDetails(item.title, details)),
          ],
        ),
      ),
    );
  }
}

/// Open to-dos, which can be completed here.
class HomeTodosCard extends ConsumerWidget {
  const HomeTodosCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final todos = ref.watch(todosProvider);
    final count = todos.value?.open.length ?? 0;
    return HomeCard(
      key: const ValueKey('home-todos'),
      icon: Symbols.checklist_rounded,
      color: AppCategoryColors.of(context).teal,
      title: count == 0 ? 'To-dos' : 'To-dos ($count)',
      onOpen: () => openTodosPage(context),
      child: todos.when(
        skipLoadingOnRefresh: true,
        skipLoadingOnReload: true,
        loading: () =>
            const AppSkeleton(label: 'Loading to-dos', child: SkeletonTile()),
        error: (_, _) => HomeCardError(
          what: 'Your to-dos',
          onRetry: () => ref.invalidate(todosProvider),
        ),
        data: (data) => data.open.isEmpty
            ? HomeCardMessage(
                icon: Symbols.task_alt_rounded,
                text: data.completed.isEmpty ? 'No open to-dos.' : 'All done.',
              )
            : Column(
                children: [
                  for (final todo in data.open.take(_shownItems))
                    _TodoRow(todo: todo, data: data),
                  if (count > _shownItems)
                    _MoreLine(count: count - _shownItems),
                ],
              ),
      ),
    );
  }
}

class _TodoRow extends ConsumerWidget {
  const _TodoRow({required this.todo, required this.data});

  final TodoItem todo;
  final TodosData data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isOverdue = data.isOverdue(todo);
    final details = [
      if (isOverdue) 'Overdue',
      ?todoDueLabel(
        todo,
        now: data.now,
        use24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
      ),
      ?data.listOf(todo)?.name,
    ].join(' · ');
    return Row(
      children: [
        Semantics(
          label: 'Mark "${todo.title}" done',
          child: Checkbox(
            key: ValueKey('home-todo-check-${todo.id}'),
            value: false,
            materialTapTargetSize: MaterialTapTargetSize.padded,
            onChanged: (_) => completeTodoWithUndo(
              controller: ref.read(plannerControllerProvider),
              messenger: ScaffoldMessenger.of(context),
              id: todo.id,
              title: todo.title,
            ),
          ),
        ),
        Expanded(
          child: _TitleAndDetails(todo.title, details, isUrgent: isOverdue),
        ),
      ],
    );
  }
}

class _TitleAndDetails extends StatelessWidget {
  const _TitleAndDetails(this.title, this.details, {this.isUrgent = false});

  final String title;
  final String details;
  final bool isUrgent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        if (details.isNotEmpty)
          Text(
            details,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: isUrgent
                  ? theme.colorScheme.error
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }
}

class _MoreLine extends StatelessWidget {
  const _MoreLine({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.xs),
    child: Align(
      alignment: Alignment.centerLeft,
      child: Text(
        'And $count more',
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    ),
  );
}
