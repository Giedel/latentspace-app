import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ai/agent/agent_status.dart';
import '../../../core/database/app_database.dart';
import '../../../core/database/database_providers.dart';

/// All finished tasks, newest first (ordering is provided by the DAO).
///
/// Auto-disposed so the query stream is released once the history page is
/// unmounted. The task detail page keeps its own per-task subscriptions alive
/// while it is visible.
final terminalTasksProvider = StreamProvider.autoDispose<List<AgentTask>>((
  ref,
) {
  return ref
      .watch(agentTaskRepositoryProvider)
      .watchTasks(
        statuses: const {
          AgentTaskStatus.completed,
          AgentTaskStatus.failed,
          AgentTaskStatus.interrupted,
          AgentTaskStatus.cancelled,
        },
      );
});

final taskByIdProvider = StreamProvider.autoDispose.family<AgentTask?, String>((
  ref,
  taskId,
) {
  return ref.watch(agentTaskRepositoryProvider).watchById(taskId);
});

final taskEventsProvider = StreamProvider.autoDispose
    .family<List<AgentEvent>, String>((ref, taskId) {
      return ref.watch(agentEventRepositoryProvider).watchForTask(taskId);
    });

final taskToolCallsProvider = StreamProvider.autoDispose
    .family<List<AgentToolCall>, String>((ref, taskId) {
      return ref.watch(agentToolCallDaoProvider).watchForTask(taskId);
    });
