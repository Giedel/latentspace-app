import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ai/agent/agent_status.dart';
import '../../../core/database/app_database.dart';
import '../../../core/database/database_providers.dart';

/// Why an item is part of Today's Focus.
enum FocusItemKind {
  /// Work that stopped without finishing and can be picked up again.
  needsAttention('Needs attention');

  const FocusItemKind(this.label);

  final String label;
}

/// One real item that deserves attention when the app opens.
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

/// Real, dated items for the Home "Today's Focus" section.
///
/// The app has no calendar, reminder, or planner tables yet, so the only
/// genuinely actionable dated records are agent tasks that ended in a retryable
/// state: `failed` and `interrupted`. Nothing is synthesised here, and when no
/// such task exists the section shows an honest empty state.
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
    kind: FocusItemKind.needsAttention,
    timestamp: task.completedAt ?? task.createdAt,
  );
}
