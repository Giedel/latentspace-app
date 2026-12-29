import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/theme/app_status_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/agent_status_display.dart';
import '../../../shared/friendly_time.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../../shared/widgets/status_chip.dart';

import 'package:material_symbols_icons/symbols.dart';

/// Compact summary row for a finished task.
class TaskHistoryTile extends StatelessWidget {
  const TaskHistoryTile({
    super.key,
    required this.task,
    required this.onTap,
    this.selected = false,
  });

  final AgentTask task;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final timestamp = task.completedAt ?? task.createdAt;
    final statusColor = taskStatusColor(
      AppStatusColors.of(context),
      task.status,
    );

    return AppSurface(
      tone: AppSurfaceTone.plain,
      border: true,
      selected: selected,
      radius: AppRadius.lg,
      padding: const EdgeInsets.all(AppSpacing.lg),
      onTap: onTap,
      semanticLabel:
          'Task: ${task.title?.trim().isNotEmpty == true ? task.title! : 'Agent Task'}',
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.11),
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Icon(
              Symbols.checklist_rounded,
              size: AppSizes.iconMd,
              color: statusColor,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  task.title?.trim().isNotEmpty == true
                      ? task.title!
                      : 'Agent Task',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: AppSpacing.xs),
                Row(
                  children: [
                    StatusChip(
                      label: taskStatusLabel(task.status),
                      color: statusColor,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        friendlyTimestamp(timestamp),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Icon(
            Symbols.chevron_right_rounded,
            size: AppSizes.iconMd,
            color: colors.onSurfaceVariant.withValues(alpha: 0.55),
          ),
        ],
      ),
    );
  }
}
