import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ai/agent/agent_coordinator.dart';
import '../../../core/ai/agent/agent_response.dart';
import '../../../core/ai/agent/agent_runner.dart';
import '../../../core/ai/agent/agent_runner_models.dart';
import '../../../core/ai/agent/agent_status.dart';
import '../../../core/database/app_database.dart';
import '../../../core/database/database_providers.dart';
import '../../../core/services/agent_workspace_providers.dart';
import '../../../core/services/service_providers.dart';
import '../models/agent_task_session_state.dart';

/// Bridges [AgentRunner] callbacks to immutable UI state.
///
/// The notifier is intentionally **not** auto-disposed so an in-flight task
/// keeps running and its state survives navigating away from the task page.
///
/// Permission authority stays in [AgentRunner]/`ToolPermissionPolicy`; this
/// controller only forwards the user's explicit decisions.
class AgentTaskSession extends Notifier<AgentTaskSessionState> {
  Completer<UnderstandingDecision>? _understandingCompleter;
  Completer<ToolPermissionGrant>? _permissionCompleter;
  StreamSubscription<AgentTask?>? _taskSubscription;
  StreamSubscription<List<AgentEvent>>? _eventSubscription;
  StreamSubscription<List<AgentToolCall>>? _toolCallSubscription;
  bool _disposed = false;
  bool _cancelRequested = false;
  Set<String> _internalSelectedTools = {};

  @override
  AgentTaskSessionState build() {
    ref.onDispose(_dispose);
    return const AgentTaskSessionState();
  }

  bool get isActive => state.phase.isActive;

  /// Submits [userRequest] to the runner. No-op while another task is active.
  Future<void> submit(String userRequest) async {
    final trimmed = userRequest.trim();
    if (trimmed.isEmpty || isActive) return;

    final coordinator = ref.read(agentCoordinatorProvider);
    if (coordinator.isRunning) {
      state = state.copyWith(
        errorMessage: () => 'Another task is already running.',
      );
      return;
    }

    _resetSubscriptions();
    _cancelRequested = false;
    state = AgentTaskSessionState(
      phase: AgentSessionPhase.submitting,
      userRequest: trimmed,
    );

    try {
      // The legacy Agent Task page remains workspace-backed. Chat uses the
      // same coordinator with workspace access disabled by default.
      final result = await coordinator.runTask(
        userRequest: trimmed,
        enableFilesystem: true,
        onTaskCreated: _handleTaskCreated,
        onUnderstandingConfirmation: _handleUnderstanding,
        onPermissionDecision: _handlePermissionDecision,
      );
      if (_disposed) return;
      if (_cancelRequested) {
        state = state.copyWith(phase: AgentSessionPhase.cancelled);
        return;
      }
      _applyResult(result);
    } on AgentTaskStartCancelledException {
      if (_disposed) return;
      state = state.copyWith(phase: AgentSessionPhase.cancelled);
    } on AgentRunnerBusyException catch (error) {
      if (_disposed) return;
      _applyFailure(error.message);
    } catch (error) {
      if (_disposed) return;
      // A failure before a task row exists is most likely workspace
      // provisioning; clear the cached error so the user can retry.
      if (state.taskId == null) {
        ref.invalidate(agentWorkspaceProvider);
      }
      _applyFailure('Failed to start task: $error');
    }
  }

  /// Approves the current understanding, granting only [selectedTools].
  void approveUnderstanding() {
    final completer = _understandingCompleter;
    if (completer == null || completer.isCompleted) return;
    final granted = state.selectedTools.toList(growable: false);
    _understandingCompleter = null;
    state = state.copyWith(
      phase: AgentSessionPhase.running,
      proposal: () => null,
      // selectedTools tracked for display only; does not gate tool availability.

    );
    completer.complete(UnderstandingDecision.approve(grantedTools: granted));
  }

  /// Requests a revised understanding. The user must approve it again.
  void correctUnderstanding(String correction) {
    final trimmed = correction.trim();
    final completer = _understandingCompleter;
    if (trimmed.isEmpty || completer == null || completer.isCompleted) return;
    _understandingCompleter = null;
    state = state.copyWith(
      phase: AgentSessionPhase.submitting,
      proposal: () => null,
      // selectedTools tracked for display only; does not gate tool availability.

    );
    completer.complete(UnderstandingDecision.correct(trimmed));
  }

  void toggleToolSelection(String toolName, bool selected) {
    final next = {...state.selectedTools};
    if (selected) {
      if (state.proposal?.allowedTools.contains(toolName) ?? false) {
        next.add(toolName);
      }
    } else {
      next.remove(toolName);
    }
    state = state.copyWith(selectedTools: next);
  }

  /// Forwards the user's explicit permission choice to the runner.
  void resolvePermission(ToolPermissionGrant grant) {
    final completer = _permissionCompleter;
    if (completer == null || completer.isCompleted) return;
    _permissionCompleter = null;
    state = state.copyWith(
      phase: AgentSessionPhase.running,
      permissionRequest: () => null,
    );
    completer.complete(grant);
  }

  /// Requests cooperative cancellation and unblocks any pending prompt.
  Future<void> cancel() async {
    final coordinator = ref.read(agentCoordinatorProvider);
    if (!isActive && !coordinator.isRunning) return;
    _cancelRequested = true;
    if (!_disposed) {
      state = state.copyWith(phase: AgentSessionPhase.cancelling);
    }
    _resolvePendingPromptsAsCancelled();
    await coordinator.cancelActiveTask();
  }

  void _handleTaskCreated(String taskId) {
    if (_disposed) return;
    _resetSubscriptions();
    state = state.copyWith(
      phase: AgentSessionPhase.running,
      taskId: () => taskId,
    );

    final tasks = ref.read(agentTaskRepositoryProvider);
    _taskSubscription = tasks.watchById(taskId).listen((task) {
      if (task == null || !_isCurrentActiveTask(taskId)) return;
      // A queued update from a previous task must not overwrite the session.
      if (task.id != state.taskId) return;
      state = state.copyWith(taskStatus: () => task.status);
    });
    _eventSubscription = ref
        .read(agentEventRepositoryProvider)
        .watchForTask(taskId)
        .listen((events) {
          if (!_isCurrentActiveTask(taskId)) return;
          if (events.any((event) => event.taskId != state.taskId)) return;
          state = state.copyWith(events: events);
        });
    _toolCallSubscription = ref
        .read(agentToolCallDaoProvider)
        .watchForTask(taskId)
        .listen((calls) {
          if (!_isCurrentActiveTask(taskId)) return;
          if (calls.any((call) => call.taskId != state.taskId)) return;
          state = state.copyWith(toolCalls: calls);
        });
  }

  /// True when a stream update still belongs to the active session task.
  bool _isCurrentActiveTask(String taskId) =>
      !_disposed && state.phase.isActive && state.taskId == taskId;

  Future<UnderstandingDecision> _handleUnderstanding(
    UnderstandingProposal proposal,
  ) {
    if (_disposed) {
      return Future.value(const UnderstandingDecision.cancel());
    }
    if (_understandingCompleter?.isCompleted ?? false) {
      _understandingCompleter = null;
    }
    final completer = Completer<UnderstandingDecision>();
    _understandingCompleter = completer;
    state = state.copyWith(
      phase: AgentSessionPhase.awaitingUnderstanding,
      proposal: () => proposal,
      selectedTools: _internalSelectedTools,
      errorMessage: () => null,
    );
    return completer.future;
  }

  Future<ToolPermissionGrant> _handlePermissionDecision(
    ToolPermissionRequest request,
  ) {
    if (_disposed) {
      return Future.value(ToolPermissionGrant.deny);
    }
    if (_permissionCompleter?.isCompleted ?? false) {
      _permissionCompleter = null;
    }
    final completer = Completer<ToolPermissionGrant>();
    _permissionCompleter = completer;
    state = state.copyWith(
      phase: AgentSessionPhase.awaitingPermission,
      permissionRequest: () => request,
    );
    return completer.future;
  }

  void _applyResult(AgentRunResult result) {
    final phase = switch (result.status) {
      AgentTaskStatus.completed => AgentSessionPhase.completed,
      AgentTaskStatus.cancelled => AgentSessionPhase.cancelled,
      AgentTaskStatus.failed => AgentSessionPhase.failed,
      _ => AgentSessionPhase.failed,
    };
    // The terminal result is authoritative for phase and persisted status.
    state = state.copyWith(
      phase: phase,
      taskId: () => result.taskId,
      taskStatus: () => result.status,
      finalAnswer: () => result.finalAnswer,
      errorMessage: () => phase == AgentSessionPhase.failed
          ? (result.errorDetails ??
                'Task ended with status "${result.status}".')
          : null,
      proposal: () => null,
      permissionRequest: () => null,
      // selectedTools tracked for display only; does not gate tool availability.

    );
    // Unblock any open prompt without approving, then stop watching progress.
    _resolvePendingPromptsAsCancelled();
    _resetSubscriptions();
  }

  void _applyFailure(String message) {
    state = state.copyWith(
      phase: AgentSessionPhase.failed,
      errorMessage: () => message,
      proposal: () => null,
      permissionRequest: () => null,
      // selectedTools tracked for display only; does not gate tool availability.

    );
    _resolvePendingPromptsAsCancelled();
    _resetSubscriptions();
  }

  void _resolvePendingPromptsAsCancelled() {
    final understanding = _understandingCompleter;
    _understandingCompleter = null;
    if (understanding != null && !understanding.isCompleted) {
      understanding.complete(const UnderstandingDecision.cancel());
    }
    final permission = _permissionCompleter;
    _permissionCompleter = null;
    if (permission != null && !permission.isCompleted) {
      permission.complete(ToolPermissionGrant.deny);
    }
  }

  void _resetSubscriptions() {
    _taskSubscription?.cancel();
    _eventSubscription?.cancel();
    _toolCallSubscription?.cancel();
    _taskSubscription = null;
    _eventSubscription = null;
    _toolCallSubscription = null;
  }

  /// Runs only on container teardown (app shutdown); never cancels the run.
  void _dispose() {
    _disposed = true;
    _resetSubscriptions();
    _resolvePendingPromptsAsCancelled();
  }
}

/// Global, non-auto-disposed session provider so tasks survive navigation.
final agentTaskSessionProvider =
    NotifierProvider<AgentTaskSession, AgentTaskSessionState>(
      AgentTaskSession.new,
    );
