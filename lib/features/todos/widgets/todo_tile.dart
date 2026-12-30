import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../../shared/widgets/status_chip.dart';
import '../../planner/utils/planner_display.dart';
import '../providers/todos_providers.dart';

/// "Due today · 18:00", or null for a to-do without a due date.
String? todoDueLabel(
  TodoItem todo, {
  required DateTime now,
  required bool use24HourFormat,
}) {
  final dueAt = todo.dueAt;
  if (dueAt == null) return null;
  final day = plannerDayLabel(dueAt, now: now);
  final time = plannerTimeLabel(dueAt, use24HourFormat: use24HourFormat);
  return 'Due $day · $time';
}

/// One to-do: a checkbox, the title, and when it is due.
class TodoTile extends StatelessWidget {
  const TodoTile({
    super.key,
    required this.todo,
    required this.data,
    required this.onToggle,
    required this.onTap,
  });

  final TodoItem todo;
  final TodosData data;
  final VoidCallback onToggle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDone = todo.completedAt != null;
    final isOverdue = data.isOverdue(todo);
    final details = [
      if (!isDone)
        ?todoDueLabel(
          todo,
          now: data.now,
          use24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
        ),
      ?data.listOf(todo)?.name,
    ].join(' · ');

    return AppSurface(
      tone: AppSurfaceTone.plain,
      border: true,
      radius: AppRadius.lg,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.sm,
        AppSpacing.sm,
        AppSpacing.lg,
        AppSpacing.sm,
      ),
      onTap: onTap,
      semanticLabel: [
        isDone ? 'Completed to-do' : 'To-do',
        todo.title,
        if (isOverdue) 'overdue',
        if (details.isNotEmpty) details,
      ].join(', '),
      child: Row(
        children: [
          Semantics(
            label: isDone
                ? 'Reopen "${todo.title}"'
                : 'Mark "${todo.title}" done',
            child: Checkbox(
              key: ValueKey('todo-check-${todo.id}'),
              value: isDone,
              onChanged: (_) => onToggle(),
              materialTapTargetSize: MaterialTapTargetSize.padded,
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  todo.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: isDone ? colors.onSurfaceVariant : null,
                    decoration: isDone ? TextDecoration.lineThrough : null,
                  ),
                ),
                if (details.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    details,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
                if (isOverdue) ...[
                  const SizedBox(height: AppSpacing.xs),
                  StatusChip(label: 'Overdue', color: colors.error),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
