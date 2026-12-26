import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../ai/agent/agent_status.dart';
import '../database/app_database.dart';

/// Outcome of a startup recovery pass.
class RecoveryResult {
  const RecoveryResult({
    required this.recoveredTaskIds,
    this.failedTaskIds = const [],
  });

  final List<String> recoveredTaskIds;

  /// Tasks that could not be recovered due to an unexpected database error.
  ///
  /// Kept separate so one damaged task record never blocks recovery of other
  /// valid orphaned tasks.
  final List<String> failedTaskIds;

  int get recoveredCount => recoveredTaskIds.length;
  int get failedCount => failedTaskIds.length;
}

/// Detects tasks that were left active by a previous process and marks them as
/// interrupted so they can be retried.
///
/// This is a foundation skeleton. It is intentionally not started from the UI
/// yet; a later phase invokes it during app launch once the agent loop exists.
class RecoveryService {
  RecoveryService(this._db, {Uuid? uuid}) : _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final Uuid _uuid;

  /// Marks every queued/running/waiting task as interrupted and appends a
  /// `TASK_INTERRUPTED` event under its current attempt.
  Future<RecoveryResult> recoverInterruptedTasks({
    DateTime? now,
    Future<void> Function(String taskId)? beforeRecoverTask,
  }) async {
    final timestamp = now ?? DateTime.now();
    final orphaned = await _db.agentTaskDao.getByStatuses(
      AgentTaskStatus.active,
    );
    final recovered = <String>[];
    final failed = <String>[];

    for (final task in orphaned) {
      try {
        if (beforeRecoverTask != null) {
          await beforeRecoverTask(task.id);
        }
        final didRecover = await _db.transaction(() async {
          final rows = await _db.agentTaskDao.updateStatus(
            task.id,
            AgentTaskStatus.interrupted,
            errorDetails:
                'Recovered after an interrupted run. The task can be retried.',
            completedAt: timestamp,
            onlyIfStatusIn: AgentTaskStatus.active,
          );
          if (rows == 0) return false;

          final sequence = await _db.agentEventDao.nextSequence(
            task.id,
            task.attemptCount,
          );
          await _db.agentEventDao.insertEvent(
            AgentEventsCompanion.insert(
              id: _uuid.v4(),
              taskId: task.id,
              attemptNumber: Value(task.attemptCount),
              sequence: sequence,
              eventType: AgentEventType.taskInterrupted,
              description:
                  'Task was interrupted before completion and can be retried.',
              status: const Value(AgentEventStatus.failed),
              startedAt: timestamp,
              completedAt: Value(timestamp),
            ),
          );
          final unfinishedCalls = (await _db.agentToolCallDao.getForTask(
            task.id,
          )).where((call) => call.completedAt == null).toList();
          for (final call in unfinishedCalls) {
            await _db.agentToolCallDao.complete(
              call.id,
              errorDetails: 'The tool call was interrupted by app restart and its outcome is uncertain.',
              completedAt: timestamp,
            );
          }
          return true;
        });

        if (didRecover) recovered.add(task.id);
      } catch (error) {
        failed.add(task.id);
        if (kDebugMode) {
          debugPrint('Failed to recover interrupted task ${task.id}: $error');
        }
      }
    }

    return RecoveryResult(recoveredTaskIds: recovered, failedTaskIds: failed);
  }
}
