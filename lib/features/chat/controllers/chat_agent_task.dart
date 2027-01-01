import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ai/agent/agent_conversation.dart';
import '../../../core/ai/agent/agent_coordinator.dart';
import '../../../core/ai/agent/agent_runner_models.dart';
import '../../../core/ai/agent/agent_status.dart';
import '../../../core/ai/runtime/inference_failure.dart';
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

/// Runs the messages of a chat, one at a time: shows the words as they come,
/// follows the stored progress once there is a task, asks the user for
/// permission, and saves the outcome as the assistant's message.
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

  /// The message that is being answered, until its outcome is saved.
  Future<void>? _running;

  /// Whether the model called a function. Until then it is only talking, and
  /// the chat shows no activity.
  bool _hasActed = false;

  ChatState get _state => _readState();
  set _state(ChatState next) => _writeState(next);

  ConversationManager get _manager => _ref.read(conversationManagerProvider);

  void dispose() {
    _disposed = true;
    stopWatching();
    _resolvePendingPromptsAsCancelled();
  }

  bool get isRunning => _running != null;

  /// Answers [request] and saves the outcome. Returns whether the assistant
  /// finished its reply.
  Future<bool> run(
    String request, {
    required ({String conversationId, String userMessageId}) interaction,
    required String assistantMessageId,
    required AgentConversation conversation,
    required bool enableFilesystem,
  }) async {
    final done = Completer<void>();
    _running = done.future;
    _hasActed = false;
    final buffer = StreamingMessageBuffer(
      manager: _manager,
      messageId: assistantMessageId,
    );
    _state = _state.copyWith(
      isGenerating: true,
      // The last request's activity does not belong to this answer.
      agent: const AgentTaskSessionState(),
      streamingMessageId: () => assistantMessageId,
      streamingContent: () => '',
      errorMessage: () => null,
      preApprovalProgress: () => PreApprovalProgress.thinking,
    );
    conversation.onText = (text) {
      if (_disposed) return;
      if (!_hasActed) buffer.update(text);
      _state = _state.copyWith(
        streamingContent: () => _joinReply(conversation.introduction, text),
        preApprovalProgress: () => null,
      );
    };
    conversation.onActivity = (function, activity) {
      if (_disposed) return;
      if (!_hasActed) {
        _hasActed = true;
        unawaited(buffer.release());
        _showActivity(request, assistantMessageId, conversation.introduction);
      }
      _state = _state.copyWith(
        agent: _state.agent.copyWith(activity: stepLabel(function, activity)),
      );
    };

    try {
      final result = await _execute(
        request,
        interaction: interaction,
        assistantMessageId: assistantMessageId,
        conversation: conversation,
        enableFilesystem: enableFilesystem,
      );
      await buffer.release();
      if (_disposed) return false;
      await _finish(
        result,
        assistantMessageId: assistantMessageId,
        introduction: conversation.introduction,
        spoken: buffer.content,
      );
      return !_disposed && result.status == AgentTaskStatus.completed;
    } finally {
      _running = null;
      done.complete();
    }
  }

  /// Runs the request. Every problem becomes a failed result.
  Future<AgentRunResult> _execute(
    String request, {
    required ({String conversationId, String userMessageId}) interaction,
    required String assistantMessageId,
    required AgentConversation conversation,
    required bool enableFilesystem,
  }) async {
    AgentRunResult failed(String message) => AgentRunResult(
      taskId: _state.agent.taskId ?? '',
      status: AgentTaskStatus.failed,
      errorDetails: message,
    );
    try {
      return await _ref
          .read(agentCoordinatorProvider)
          .runTask(
            userRequest: request,
            conversationId: interaction.conversationId,
            userMessageId: interaction.userMessageId,
            assistantMessageId: assistantMessageId,
            conversation: conversation,
            enableFilesystem: enableFilesystem,
            onTaskCreated: _handleTaskCreated,
            onPermissionDecision: _handlePermissionDecision,
          );
    } on AgentTaskStartCancelledException {
      return const AgentRunResult(
        taskId: '',
        status: AgentTaskStatus.cancelled,
      );
    } on AgentRunnerBusyException catch (error) {
      return failed(error.message);
    } catch (error, stackTrace) {
      developer.log(
        'Could not answer the message.',
        name: 'ChatAgentTask',
        error: error,
        stackTrace: stackTrace,
      );
      return failed(
        _hasActed
            ? 'Failed to start task: $error'
            : inferenceFailureMessage(classifyInferenceFailure(error)),
      );
    }
  }

  /// From the first function on, the chat shows what the assistant is doing.
  void _showActivity(
    String request,
    String assistantMessageId,
    String introduction,
  ) {
    _state = _state.copyWith(
      isStartingAgent: true,
      streamingContent: () => introduction,
      preApprovalProgress: () => null,
      agent: AgentTaskSessionState(
        phase: AgentSessionPhase.submitting,
        userRequest: request,
        messageId: assistantMessageId,
        introduction: introduction,
      ),
    );
  }

  /// What the assistant said it would do, followed by the outcome.
  static String _joinReply(String introduction, String text) => [
    if (introduction.isNotEmpty) introduction,
    if (text.trim().isNotEmpty) text.trim(),
  ].join('\n\n');

  /// Stops the message that is being answered.
  ///
  /// Completes once the chat is free again if the assistant was only talking.
  /// Once it acts, the running action and the cleanup may take a while, and the
  /// chat shows that it is stopping.
  Future<void> stop() async {
    final running = _running;
    if (running == null) return;
    final wasTalking = !_hasActed;
    if (!wasTalking) {
      _state = _state.copyWith(
        agent: _state.agent.copyWith(phase: AgentSessionPhase.cancelling),
      );
    }
    _resolvePendingPromptsAsCancelled();
    var failed = false;
    try {
      await _ref
          .read(agentCoordinatorProvider)
          .cancelActiveTask(expectedTaskId: _state.agent.taskId);
    } catch (error, stackTrace) {
      failed = true;
      developer.log(
        'Could not stop cleanly.',
        name: 'ChatAgentTask',
        error: error,
        stackTrace: stackTrace,
      );
    }
    if (wasTalking) await running;
    if (failed && !_disposed) {
      _state = _state.copyWith(
        errorMessage: () =>
            'Could not stop the response cleanly. Please try again.',
      );
    }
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

  /// Saves the outcome as the assistant's message, then frees the chat.
  ///
  /// [spoken] is what the model wrote before it was stopped or failed without
  /// calling a function.
  Future<void> _finish(
    AgentRunResult result, {
    required String assistantMessageId,
    required String introduction,
    required String spoken,
  }) async {
    final report = _hasActed ? await _prepareCancellationReport(result) : null;
    if (_disposed) return;
    final phase = switch (result.status) {
      AgentTaskStatus.completed => AgentSessionPhase.completed,
      AgentTaskStatus.cancelled => AgentSessionPhase.cancelled,
      _ => AgentSessionPhase.failed,
    };
    final problem = phase == AgentSessionPhase.failed
        ? result.errorDetails ?? 'Task ended with status "${result.status}".'
        : null;

    String orElse(String fallback) {
      final answer = result.finalAnswer?.trim() ?? '';
      return answer.isEmpty ? fallback : answer;
    }

    // Cleanup removes the linked messages together with the cancelled task.
    // Only `cleaned` proves this run handled them; every other status keeps
    // normal finalization.
    final isRemoved =
        result.cancellationCleanup?.status == CancellationCleanupStatus.cleaned;
    final isSaved =
        isRemoved ||
        await _save(assistantMessageId, phase, switch (phase) {
          _ when !_hasActed => orElse(spoken),
          AgentSessionPhase.completed => _joinReply(
            introduction,
            orElse('Agent task completed.'),
          ),
          AgentSessionPhase.cancelled => switch (report?.messageText) {
            final text? when text.isNotEmpty => text,
            _ => orElse('Agent task cancelled.'),
          },
          _ => _joinReply(introduction, orElse(problem!)),
        });
    if (_disposed) return;

    // Without a task and a problem there is no activity to show.
    final showsActivity =
        _hasActed &&
        !(phase == AgentSessionPhase.completed && result.taskId.isEmpty);
    final error = isSaved
        ? (_hasActed ? null : problem)
        : 'Could not save the assistant response.';
    _state = _state.copyWith(
      isGenerating: false,
      isStartingAgent: false,
      streamingMessageId: () => null,
      streamingContent: () => null,
      preApprovalProgress: () => null,
      errorMessage: error == null ? null : () => error,
      agent: showsActivity
          ? _state.agent.copyWith(
              phase: phase,
              taskId: () => result.taskId.isEmpty ? null : result.taskId,
              taskStatus: () => result.status,
              goalOutcome: () => result.goalOutcome?.wire,
              finalAnswer: () => result.finalAnswer,
              errorMessage: () => problem,
              permissionRequest: () => null,
              cancellationReport: () => report,
            )
          : const AgentTaskSessionState(),
    );
    _resolvePendingPromptsAsCancelled();
    stopWatching();
  }

  /// Returns false when the message could not be saved as it should be.
  Future<bool> _save(
    String messageId,
    AgentSessionPhase phase,
    String content,
  ) async {
    try {
      await switch (phase) {
        AgentSessionPhase.completed => _manager.completeAssistantMessage(
          messageId,
          content: content,
        ),
        AgentSessionPhase.cancelled => _manager.cancelAssistantMessage(
          messageId,
          content: content,
        ),
        _ => _manager.failAssistantMessage(messageId, content: content),
      };
      return true;
    } catch (error, stackTrace) {
      developer.log(
        'Could not save the assistant response.',
        name: 'ChatAgentTask',
        error: error,
        stackTrace: stackTrace,
      );
    }
    if (phase != AgentSessionPhase.failed) {
      try {
        await _manager.failAssistantMessage(
          messageId,
          content: 'Could not save the assistant response.',
        );
      } catch (error, stackTrace) {
        developer.log(
          'Could not save that the response failed.',
          name: 'ChatAgentTask',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    return false;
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
