import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../providers/history_providers.dart';
import '../widgets/task_history_tile.dart';
import 'task_detail_page.dart';

/// Lists finished agent tasks and opens their persisted detail view.
class TaskHistoryPage extends ConsumerWidget {
  const TaskHistoryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final tasks = ref.watch(terminalTasksProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Task History')),
      body: tasks.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Could not load history: $error'),
          ),
        ),
        data: (items) {
          if (items.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.history,
                      size: 56,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'No finished tasks yet.',
                      style: theme.textTheme.titleMedium,
                    ),
                  ],
                ),
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final task = items[index];
              return TaskHistoryTile(
                task: task,
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (context) => TaskDetailPage(taskId: task.id),
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}
