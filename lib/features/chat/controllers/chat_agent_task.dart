import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ai/agent/agent_conversation.dart';
import '../../../core/ai/agent/agent_coordinator.dart';
import '../../../core/ai/agent/agent_runner_models.dart';
import '../../../core/ai/agent/agent_status.dart';
import '../../../core/cancellation/cancellation_cleanup_result.dart';
import '../../../core/cancellation/cancellation_report_reason.dart';
import '../../../core/conversations/conversation_manager.dart';
import '../../../core/database/app_database.dart';
import '../../../core/database/database_providers.dart';
import '../../../core/services/service_providers.dart';
import '../../../shared/agent_status_display.dart';
import '../../agent/models/agent_task_session_state.dart';
import '../../agent/models/cancellation_report.dart';
import '../models/chat_state.dart';

/// The Agent Task side of a chat: runs one task at a time, follows its stored
/// progress, asks the user what it needs to know, and saves the outcome as the
/// assistant's message.
///
/// Works on the state of the chat it belongs to.
class ChatAgentTask {
  ChatAgentTask(
    this._ref, {
    required this._readState,
    required this._writeState,
  });

  final Ref _ref;
  final ChatState Function() _readState;
  final void Function(ChatState) _writeState;

  StreamSubscription<AgentTask?>? _taskSubscription;
  StreamSubscription<List<AgentEvent>>? _eventSubscription;
  StreamSubscription<List<AgentToolCall>>? _toolCallSubscription;
  Completer<ToolPermissionGrant>? _permissionCompleter;
  bool _disposed = false;
  int _runSerial = 0;

  ChatState get _state => _readState();
  set _state(ChatState next) => _writeState(next);

  ConversationManager get _manager => _ref.read(conversationManagerProvider);

  void dispose() {
    _disposed = true;
    stopWatching();
    _resolvePendingPromptsAsCancelled();
  }

  /// Runs [request] and saves its outcome. Returns whether it completed and no
  /// newer task has replaced it.
  Future<bool> run(
    String request, {
    required ({String conversationId, String userMessageId}) interaction,
    required String assistantMessageId,
    required AgentConversation conversation,
    required bool enableFilesystem,
    required String introduction,
  }) async {
    final conversationId = interaction.conversationId;
    final run = ++_runSerial;
    // Reset the previous run before starting this one so its subscriptions and
    // pending prompts never leak into the new run.
    stopWatching();
    _resolvePendingPromptsAsCancelled();
    _state = _state.copyWith(
      isGenerating: true,
      isStartingAgent: true,
      errorMessage: () => null,
      preApprovalProgress: () => null,
      agent: AgentTaskSessionState(
        phase: AgentSessionPhase.submitting,
        userRequest: request,
        messageId: assistantMessageId,
        introduction: introduction,
      ),
    );
    conversation.introduction = introduction;
    conversation.onText = (text) {
      if (_disposed || run != _runSerial) return;
      _state = _state.copyWith(
        streamingMessageId: () => assistantMessageId,
        streamingContent: () => _joinReply(introduction, text),
      );
    };
    conversation.onText?.call('');
    conversation.onActivity = (function, activity) {
      if (_disposed || run != _runSerial) return;
      _state = _state.copyWith(
        agent: _state.agent.copyWith(activity: stepLabel(function, activity)),
      );
    };

    try {
      final result = await _ref
          .read(agentCoordinatorProvider)
          .runTask(
            userRequest: request,
            conversationId: conversationId,
            userMessageId: interaction.userMessageId,
            assistantMessageId: assistantMessageId,
            conversation: conversation,
            enableFilesystem: enableFilesystem,
            onTaskCreated: _handleTaskCreated,
            onPermissionDecision: _handlePermissionDecision,
          );
      if (_disposed || run != _runSerial) return false;
      await _finishAgentRun(
        result,
        run: run,
        assistantMessageId: assistantMessageId,
        introduction: introduction,
      );
    } on AgentTaskStartCancelledException {
      await _finishAgentRun(
        const AgentRunResult(taskId: '', status: AgentTaskStatus.cancelled),
        run: run,
        assistantMessageId: assistantMessageId,
      );
    } on AgentRunnerBusyException catch (error) {
      await _finishAgentRun(
        AgentRunResult(
          taskId: '',
          status: AgentTaskStatus.failed,
          errorDetails: error.message,
        ),
        run: run,
        assistantMessageId: assistantMessageId,
      );
    } catch (error) {
      await _finishAgentRun(
        AgentRunResult(
          taskId: _state.agent.taskId ?? '',
          status: AgentTaskStatus.failed,
          errorDetails: 'Failed to start task: $error',
        ),
        run: run,
        assistantMessageId: assistantMessageId,
      );
    }
    return !_disposed &&
        run == _runSerial &&
        _state.agent.phase == AgentSessionPhase.completed;
  }

  /// What the assistant said it would do, followed by the outcome.
  static String _joinReply(String introduction, String text) => [
    if (introduction.isNotEmpty) introduction,
    if (text.trim().isNotEmpty) text.trim(),
  ].join('\n\n');

  Future<void> cancel() async {
    if (!_state.hasActiveAgent) return;
    final taskId = _state.agent.taskId;
    _state = _state.copyWith(
      agent: _state.agent.copyWith(phase: AgentSessionPhase.cancelling),
    );
    _resolvePendingPromptsAsCancelled();
    await _ref
        .read(agentCoordinatorProvider)
        .cancelActiveTask(expectedTaskId: taskId);
  }

  void resolvePermission(ToolPermissionGrant grant) {
    final completer = _permissionCompleter;
    if (completer == null || completer.isCompleted) return;
    _permissionCompleter = null;
    _state = _state.copyWith(
      agent: _state.agent.copyWith(
        phase: AgentSessionPhase.running,
        permissionRequest: () => null,
      ),
    );
    completer.complete(grant);
  }

  void _handleTaskCreated(String taskId) {
    if (_disposed) return;
    stopWatching();
    _state = _state.copyWith(
      isGenerating: false,
      isStartingAgent: false,
      agent: _state.agent.copyWith(
        phase: AgentSessionPhase.running,
        taskId: () => taskId,
      ),
    );

    final tasks = _ref.read(agentTaskRepositoryProvider);
    _taskSubscription = tasks.watchById(taskId).listen((task) {
      if (!_isCurrentActiveTask(taskId)) return;
      if (task == null || task.id != _state.agent.taskId) return;
      _state = _state.copyWith(
        agent: _state.agent.copyWith(taskStatus: () => task.status),
      );
    });
    _eventSubscription = _ref
        .read(agentEventRepositoryProvider)
        .watchForTask(taskId)
        .listen((events) {
          if (!_isCurrentActiveTask(taskId)) return;
          if (events.any((event) => event.taskId != _state.agent.taskId)) {
            return;
          }
          _state = _state.copyWith(
            agent: _state.agent.copyWith(events: events),
          );
        });
    _toolCallSubscription = _ref
        .read(agentToolCallDaoProvider)
        .watchForTask(taskId)
        .listen((calls) {
          if (!_isCurrentActiveTask(taskId)) return;
          if (calls.any((call) => call.taskId != _state.agent.taskId)) return;
          _state = _state.copyWith(
            agent: _state.agent.copyWith(toolCalls: calls),
          );
        });
  }

  bool _isCurrentActiveTask(String taskId) =>
      !_disposed &&
      _state.agent.phase.isActive &&
      _state.agent.taskId == taskId;

  Future<ToolPermissionGrant> _handlePermissionDecision(
    ToolPermissionRequest request,
  ) {
    if (_disposed) return Future.value(ToolPermissionGrant.deny);
    if (_permissionCompleter?.isCompleted ?? false) {
      _permissionCompleter = null;
    }
    final completer = Completer<ToolPermissionGrant>();
    _permissionCompleter = completer;
    _state = _state.copyWith(
      agent: _state.agent.copyWith(
        phase: AgentSessionPhase.awaitingPermission,
        permissionRequest: () => request,
      ),
    );
    return completer.future;
  }

  /// Prepares the safe cancellation report without touching UI _state.
  ///
  /// Non-cancelled runs skip the report lookup entirely. The reader never
  /// throws, and this method additionally falls back so a lookup problem can
  /// never prevent the normal message finalization.
  Future<CancellationReport?> _prepareCancellationReport(
    AgentRunResult result,
  ) async {
    if (result.status != AgentTaskStatus.cancelled) return null;

    var reasons = const <CancellationReportReason>[];
    if (result.taskId.isNotEmpty) {
      try {
        reasons = await _ref
            .read(cancellationReportReaderProvider)
            .readForTask(result.taskId);
      } catch (_) {
        reasons = const [];
      }
    }
    try {
      return CancellationReport.fromRunResult(result, reasons: reasons);
    } catch (_) {
      return null;
    }
  }

  Future<void> _finishAgentRun(
    AgentRunResult result, {
    required int run,
    required String assistantMessageId,
    String introduction = '',
  }) async {
    if (_disposed || run != _runSerial) return;

    // Prepare the report before leaving an active phase: a new task is refused
    // while the session is busy, so it cannot start during this await.
    final report = await _prepareCancellationReport(result);

    // Re-check after the only await: a stale run or a disposed controller must
    // never write state or finalize a message.
    if (_disposed || run != _runSerial) return;

    final phase = switch (result.status) {
      AgentTaskStatus.completed => AgentSessionPhase.completed,
      AgentTaskStatus.cancelled => AgentSessionPhase.cancelled,
      _ => AgentSessionPhase.failed,
    };
    // Nothing ran, so there is no activity to show.
    final answeredWithoutTask =
        phase == AgentSessionPhase.completed && result.taskId.isEmpty;
    _state = _state.copyWith(
      isGenerating: false,
      isStartingAgent: false,
      streamingMessageId: () => null,
      streamingContent: () => null,
      agent: answeredWithoutTask
          ? const AgentTaskSessionState()
          : _state.agent.copyWith(
              phase: phase,
              taskId: () => result.taskId.isEmpty ? null : result.taskId,
              taskStatus: () => result.status,
              finalAnswer: () => result.finalAnswer,
              errorMessage: () => phase == AgentSessionPhase.failed
                  ? (result.errorDetails ??
                        'Task ended with status "${result.status}".')
                  : null,
              permissionRequest: () => null,
              cancellationReport: () => report,
            ),
    );
    _resolvePendingPromptsAsCancelled();
    stopWatching();

    // Cleanup removes the linked messages together with the cancelled task.
    // Only `cleaned` proves this run handled them; every other status keeps
    // normal finalization.
    if (result.cancellationCleanup?.status ==
        CancellationCleanupStatus.cleaned) {
      return;
    }

    final content = result.finalAnswer?.trim();
    if (phase == AgentSessionPhase.completed) {
      await _manager.completeAssistantMessage(
        assistantMessageId,
        content: _joinReply(
          introduction,
          (content == null || content.isEmpty)
              ? 'Agent task completed.'
              : content,
        ),
      );
    } else if (phase == AgentSessionPhase.cancelled) {
      final reportText = report?.messageText;
      await _manager.cancelAssistantMessage(
        assistantMessageId,
        content: (reportText != null && reportText.isNotEmpty)
            ? reportText
            : (content == null || content.isEmpty)
            ? 'Agent task cancelled.'
            : content,
      );
    } else {
      await _manager.failAssistantMessage(
        assistantMessageId,
        content: _joinReply(
          introduction,
          (content == null || content.isEmpty)
              ? _state.agent.errorMessage ?? 'Agent task failed.'
              : content,
        ),
      );
    }
  }

  void _resolvePendingPromptsAsCancelled() {
    final permission = _permissionCompleter;
    _permissionCompleter = null;
    if (permission != null && !permission.isCompleted) {
      permission.complete(ToolPermissionGrant.deny);
    }
  }

  void stopWatching() {
    _taskSubscription?.cancel();
    _eventSubscription?.cancel();
    _toolCallSubscription?.cancel();
    _taskSubscription = null;
    _eventSubscription = null;
    _toolCallSubscription = null;
  }
}
