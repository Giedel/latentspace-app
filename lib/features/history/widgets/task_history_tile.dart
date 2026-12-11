import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/agent_status_display.dart';
import '../../../shared/widgets/status_chip.dart';

import 'package:material_symbols_icons/symbols.dart';

/// Compact summary row for a finished task.
class TaskHistoryTile extends StatelessWidget {
  const TaskHistoryTile({super.key, required this.task, required this.onTap});

  final AgentTask task;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final timestamp = task.completedAt ?? task.createdAt;
    return Card(
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.xs,
        ),
        leading: Container(
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: theme.colorScheme.primary.withValues(alpha: 0.09),
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
          child: Icon(
            Symbols.checklist_rounded,
            size: AppSizes.iconMd,
            color: theme.colorScheme.primary,
          ),
        ),
        title: Text(
          task.title?.trim().isNotEmpty == true ? task.title! : 'Agent Task',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: AppSpacing.xs),
          child: Row(
            children: [
              StatusChip(
                label: taskStatusLabel(task.status),
                color: taskStatusColor(task.status),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  formatDateTime(timestamp),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
