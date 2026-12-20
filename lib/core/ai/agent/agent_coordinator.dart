import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;

import '../../filesystem/filesystem_task_closeout.dart';
import '../../services/agent_workspace.dart';
import 'agent_runner.dart';
import 'agent_runner_models.dart';
import 'agent_status.dart';

/// Orchestrates Agent Task execution started from Chat.
///
/// It reuses [AgentRunner] and only decides whether a workspace-backed
/// filesystem is explicitly available for the task.
class AgentCoordinator {
  AgentCoordinator({required this.runner, required this.workspaceLoader});

  final AgentRunner runner;
  final Future<AgentWorkspace> Function() workspaceLoader;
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
      await runCloseout(workspace.taskCloseout.closeCompletedTask, result.taskId);
    }
    return result;
  }

  /// Runs closeout without ever changing the task result.
  ///
  /// A non-closed outcome or an unexpected error is logged for diagnostics;
  /// the database keeps any preserved entries and failure reports.
  @visibleForTesting
  static Future<void> runCloseout(
    Future<FilesystemCloseoutResult> Function(String taskId) close,
    String taskId,
  ) async {
    try {
      final result = await close(taskId);
      if (result.outcome != FilesystemCloseoutOutcome.closed) {
        debugPrint(
          'Filesystem closeout for $taskId did not complete: '
          '${result.outcome.name}',
        );
      }
    } catch (error) {
      debugPrint('Filesystem closeout for $taskId failed: $error');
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
