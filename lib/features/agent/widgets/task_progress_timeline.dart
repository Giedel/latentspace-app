import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../shared/agent_status_display.dart';

import 'package:material_symbols_icons/symbols.dart';

/// Renders the persisted, real activity events for a task.
///
/// Only events written by the runner are shown; no synthetic progress is
/// generated.
class TaskProgressTimeline extends StatelessWidget {
  const TaskProgressTimeline({super.key, required this.events});

  final List<AgentEvent> events;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (events.isEmpty) {
      return Text(
        'Waiting for progress…',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final event in events)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Symbols.circle,
                  size: 10,
                  color: eventStatusColor(event.status),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        event.description,
                        style: theme.textTheme.bodyMedium,
                      ),
                      Text(
                        formatDateTime(event.completedAt ?? event.startedAt),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
