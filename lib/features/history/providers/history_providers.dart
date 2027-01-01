import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ai/agent/agent_status.dart';
import '../../../core/database/app_database.dart';
import '../../../core/database/database_providers.dart';
import '../../../core/filesystem/snapshot_presence_probe.dart';
import '../../../core/reversal/journal_recovery_service.dart';
import '../../../core/reversal/recovery_assessment.dart';
import '../../../core/services/agent_workspace_providers.dart';
import '../../../core/services/service_providers.dart';
import '../../../shared/agent_status_display.dart';

/// All finished tasks, newest first (ordering is provided by the DAO), see
/// [isInHistory].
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
      )
      .map(
        (tasks) => [
          for (final task in tasks)
            if (isInHistory(task)) task,
        ],
      );
});

/// Whether a finished [task] is listed. A request where the assistant only asked
/// something back is conversation, and not a task of its own.
bool isInHistory(AgentTask task) =>
    taskResult(task.status, task.goalOutcome) != TaskResult.nothingChanged;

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

/// Read-only recovery assessment for one task.
///
/// It never triggers reversal or cleanup. When the approved snapshot root
/// cannot be resolved, snapshot checks degrade to `unknown` instead of failing
/// the whole card.
final taskRecoveryAssessmentProvider = FutureProvider.autoDispose
    .family<TaskRecoveryAssessment?, String>((ref, taskId) async {
      SnapshotPresenceProbe probe;
      try {
        final location = await ref.watch(snapshotStorageRootProvider.future);
        probe = location.isConfirmable
            ? FileSnapshotPresenceProbe(location: location)
            : const UnknownSnapshotPresenceProbe();
      } catch (_) {
        probe = const UnknownSnapshotPresenceProbe();
      }
      return JournalRecoveryService(
        journal: ref.watch(domainActionJournalDaoProvider),
        tasks: ref.watch(agentTaskDaoProvider),
        snapshots: ref.watch(fileSnapshotDaoProvider),
        reports: ref.watch(cancellationReportReaderProvider),
        snapshotProbe: probe,
      ).assessTask(taskId);
    });
