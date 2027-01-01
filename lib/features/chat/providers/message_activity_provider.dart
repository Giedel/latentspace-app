import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/database_providers.dart';
import '../models/task_activity.dart';

/// The steps saved for an assistant message, or null when it ran no task.
///
/// It reads stored data while a task runs and afterwards, so the steps are the
/// same after the app restarts.
final messageActivityProvider = FutureProvider.autoDispose
    .family<TaskActivity?, String>((ref, messageId) async {
      ref.reloadWhenChanged(
        (database) => [
          database.agentTasks,
          database.agentEvents,
          database.agentToolCalls,
        ],
      );
      final taskDao = ref.watch(agentTaskDaoProvider);
      final eventDao = ref.watch(agentEventDaoProvider);
      final toolCallDao = ref.watch(agentToolCallDaoProvider);
      final task = await taskDao.findByAssistantMessage(messageId);
      if (task == null) return null;
      return TaskActivity(
        status: task.status,
        goalOutcome: task.goalOutcome,
        completedAt: task.completedAt,
        events: await eventDao.getForTask(task.id),
        toolCalls: await toolCallDao.getForTask(task.id),
      );
    });
