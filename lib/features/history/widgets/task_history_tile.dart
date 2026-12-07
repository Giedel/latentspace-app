import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../shared/agent_status_display.dart';
import '../../../shared/widgets/status_chip.dart';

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
        title: Text(
          task.title?.trim().isNotEmpty == true
              ? task.title!
              : task.userRequest,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(
            children: [
              StatusChip(
                label: taskStatusLabel(task.status),
                color: taskStatusColor(task.status),
              ),
              const SizedBox(width: 8),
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
        trailing: const Icon(Icons.chevron_right),
      ),
    );
  }
}
