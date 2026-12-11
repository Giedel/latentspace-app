import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/empty_state.dart';
import '../providers/history_providers.dart';
import '../widgets/task_history_tile.dart';
import 'task_detail_page.dart';

import 'package:material_symbols_icons/symbols.dart';

/// Lists finished agent tasks and opens their persisted detail view.
class TaskHistoryPage extends ConsumerWidget {
  const TaskHistoryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: const EmptyState(
                  icon: Symbols.history_rounded,
                  title: 'No finished tasks yet',
                  message: 'Completed agent work will appear here.',
                ),
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final task = items[index];
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TaskHistoryTile(
                  task: task,
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (context) => TaskDetailPage(taskId: task.id),
                      ),
                    );
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }
}
