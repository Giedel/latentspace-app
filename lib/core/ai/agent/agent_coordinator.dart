import '../../services/agent_workspace.dart';
import 'agent_runner.dart';
import 'agent_runner_models.dart';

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

    return runner.runTask(
      userRequest: userRequest,
      conversationId: conversationId,
      title: title,
      userMessageId: userMessageId,
      assistantMessageId: assistantMessageId,
      workspaceId: workspace?.workspaceId,
      workspaceLabel: workspace?.label,
      fileSystem: workspace?.fileSystem,
      snapshots: workspace?.snapshots,
      onUnderstandingConfirmation: onUnderstandingConfirmation,
      onPermissionRequest: onPermissionRequest,
      onPermissionDecision: onPermissionDecision,
      onTaskCreated: onTaskCreated,
    );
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
