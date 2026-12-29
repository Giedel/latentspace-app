import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;

import '../../cancellation/cancellation_cleanup_result.dart';
import '../../cancellation/cancelled_interaction_cleanup.dart';
import '../../services/agent_workspace.dart';
import '../../services/task_closeout.dart';
import '../../memory/memory_models.dart';
import 'agent_runner.dart';
import 'agent_runner_models.dart';
import 'agent_status.dart';
import 'attached_text.dart';
import 'gateway/action_session.dart';

/// Builds the workspace-scoped cleanup service for one cancelled run.
typedef CancellationCleanupLoader =
    Future<CancellationCleanupHandle> Function();

/// Orchestrates Agent Task execution started from Chat.
///
/// It reuses [AgentRunner] and only decides whether a workspace-backed
/// filesystem is explicitly available for the task.
class AgentCoordinator {
  AgentCoordinator({
    required this.runner,
    required this.workspaceLoader,
    this.cleanupLoader,
  });

  final AgentRunner runner;
  final Future<AgentWorkspace> Function() workspaceLoader;

  /// Builds cancelled-interaction cleanup for this run, when composed.
  ///
  /// It is awaited only after a cancelled result, never for a completed or
  /// failed one.
  final CancellationCleanupLoader? cleanupLoader;
  bool _cancelRequested = false;

  bool get isRunning => runner.isRunning;

  String? get activeTaskId => runner.activeTaskId;

  Future<AgentRunResult> runTask({
    required String userRequest,
    required UnderstandingConfirmationHandler onUnderstandingConfirmation,
    String? conversationId,
    String? title,
    String? userMessageId,
    String? assistantMessageId,
    List<String> conversationContext = const [],
    List<MemoryHit>? memorySnapshot,
    AttachedText? attachment,
    ActionSession? actions,
    bool enableFilesystem = false,
    ToolPermissionHandler? onPermissionRequest,
    ToolPermissionDecisionHandler? onPermissionDecision,
    void Function(String taskId)? onTaskCreated,
  }) async {
    _cancelRequested = false;
    AgentWorkspace? workspace;
    if (enableFilesystem) {
      workspace = await workspaceLoader();
      if (_cancelRequested) {
        throw const AgentTaskStartCancelledException();
      }
    }
    if (_cancelRequested) {
      throw const AgentTaskStartCancelledException();
    }

    final result = await runner.runTask(
      userRequest: userRequest,
      conversationId: conversationId,
      title: title,
      userMessageId: userMessageId,
      assistantMessageId: assistantMessageId,
      conversationContext: conversationContext,
      memorySnapshot: memorySnapshot,
      attachment: attachment,
      actions: actions,
      workspaceId: workspace?.workspaceId,
      workspaceLabel: workspace?.label,
      fileSystem: workspace?.fileSystem,
      snapshots: workspace?.snapshots,
      filesystemActions: workspace?.filesystemActions,
      onUnderstandingConfirmation: onUnderstandingConfirmation,
      onPermissionRequest: onPermissionRequest,
      onPermissionDecision: onPermissionDecision,
      onTaskCreated: onTaskCreated,
    );

    // Only a confirmed successful completion is closed out. A closeout
    // problem never changes the task result.
    if (result.status == AgentTaskStatus.completed && workspace != null) {
      await runCloseout(
        workspace.taskCloseout.closeCompletedTask,
        result.taskId,
      );
    }

    // Only a persisted cancelled task is cleaned up, and only once per run.
    // Cleanup problems never change the cancelled task result.
    if (result.status == AgentTaskStatus.cancelled &&
        result.taskId.isNotEmpty &&
        cleanupLoader != null) {
      final cleanup = await runCancellationCleanup(() async {
        final ready = await cleanupLoader!();
        return ready.cleanup.cleanUp(
          taskId: result.taskId,
          snapshotStorage: ready.snapshotStorage,
        );
      });
      if (cleanup != null) {
        return result.withCancellationCleanup(cleanup);
      }
    }
    return result;
  }

  /// Runs cancelled-interaction cleanup without ever changing the task result.
  ///
  /// A non-removed outcome or an unexpected error is logged for diagnostics;
  /// the database keeps the preserved task, journal entries, and failure
  /// reports for recovery.
  @visibleForTesting
  static Future<CancellationCleanupResult?> runCancellationCleanup(
    Future<CancellationCleanupResult> Function() cleanup,
  ) async {
    try {
      final result = await cleanup();
      if (!result.historyRemoved) {
        debugPrint(
          'Cancellation cleanup for ${result.taskId} did not complete: '
          '${result.status.name}',
        );
      }
      return result;
    } catch (error) {
      debugPrint('Cancellation cleanup failed: $error');
      return null;
    }
  }

  /// Runs closeout without ever changing the task result.
  ///
  /// A non-closed outcome or an unexpected error is logged for diagnostics;
  /// the database keeps any preserved entries and failure reports.
  @visibleForTesting
  static Future<void> runCloseout(
    Future<TaskCloseoutResult> Function(String taskId) close,
    String taskId,
  ) async {
    try {
      final result = await close(taskId);
      if (result.outcome != TaskCloseoutOutcome.closed) {
        debugPrint(
          'Task closeout for $taskId did not complete: '
          '${result.outcome.name}',
        );
      }
    } catch (error) {
      debugPrint('Task closeout for $taskId failed: $error');
    }
  }

  Future<void> cancelActiveTask({String? expectedTaskId}) async {
    if (expectedTaskId != null && expectedTaskId != runner.activeTaskId) return;
    _cancelRequested = true;
    await runner.cancelActiveTask(expectedTaskId: expectedTaskId);
  }
}

/// Thrown when the user cancels before a task could be created.
class AgentTaskStartCancelledException implements Exception {
  const AgentTaskStartCancelledException();

  @override
  String toString() => 'Agent task start was cancelled';
}
