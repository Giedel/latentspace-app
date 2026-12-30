import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ai/agent/agent_status.dart';
import '../../../core/database/app_database.dart';
import '../../../core/database/database_providers.dart';

/// How a task of the assistant stopped.
enum FocusItemKind {
  failed('Failed'),
  interrupted('Interrupted');

  const FocusItemKind(this.label);

  final String label;
}

/// One task of the assistant that stopped and can be picked up again.
class FocusItem {
  const FocusItem({
    required this.taskId,
    required this.title,
    required this.kind,
    required this.timestamp,
  });

  final String taskId;
  final String title;
  final FocusItemKind kind;

  /// When the item became relevant (completion time, or creation time while
  /// the task has no completion timestamp).
  final DateTime timestamp;
}

/// Tasks that failed or were interrupted, for "Needs attention" on Home.
final todayFocusProvider = StreamProvider.autoDispose<List<FocusItem>>((ref) {
  return ref
      .watch(agentTaskRepositoryProvider)
      .watchTasks(statuses: AgentTaskStatus.retryable)
      .map((tasks) => tasks.map(_toFocusItem).toList(growable: false));
});

FocusItem _toFocusItem(AgentTask task) {
  final title = task.title?.trim();
  return FocusItem(
    taskId: task.id,
    title: title == null || title.isEmpty ? task.userRequest : title,
    kind: task.status == AgentTaskStatus.interrupted
        ? FocusItemKind.interrupted
        : FocusItemKind.failed,
    timestamp: task.completedAt ?? task.createdAt,
  );
}
