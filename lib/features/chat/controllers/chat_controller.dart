import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException;

import '../../../core/ai/agent/agent_coordinator.dart';
import '../../../core/ai/agent/agent_response.dart';
import '../../../core/ai/agent/agent_runner_models.dart';
import '../../../core/ai/agent/agent_status.dart';
import '../../../core/ai/runtime/inference_coordinator.dart';
import '../../../core/ai/runtime/inference_failure.dart';
import '../../../core/cancellation/cancellation_cleanup_result.dart';
import '../../../core/cancellation/cancellation_report_reason.dart';
import '../../../core/conversations/conversation_manager.dart';
import '../../../core/conversations/conversation_status.dart';
import '../../../core/database/app_database.dart';
import '../../../core/database/database_providers.dart';
import '../../../core/memory/memory_models.dart';
import '../../../core/services/service_providers.dart';
import '../../agent/models/agent_task_session_state.dart';
import '../../agent/models/cancellation_report.dart';
import '../services/assistant_intent.dart';
import '../services/assistant_intent_router.dart';
import '../../../core/ai/agent/tools/agent_tool.dart';
import '../services/chat_prompt_builder.dart';
import '../services/conversation_subscription_manager.dart';
import '../models/chat_state.dart';

/// Owns unified Chat state: normal local-model messages and Agent Task runs.
///
/// The notifier is not auto-disposed so an in-flight task or response survives
/// navigating away from Chat.
class ChatController extends Notifier<ChatState> {
  late final ConversationSubscriptionManager _subscriptionManager;
  StreamSubscription<AgentTask?>? _taskSubscription;
  StreamSubscription<List<AgentEvent>>? _eventSubscription;
  StreamSubscription<List<AgentToolCall>>? _toolCallSubscription;
  StreamSubscription<String>? _generationSubscription;

  StreamingMessageBuffer? _assistantBuffer;
  InferenceOperation? _chatOperation;
  InferenceOperation? _intentOperation;
  Completer<UnderstandingDecision>? _understandingCompleter;
  Completer<ToolPermissionGrant>? _permissionCompleter;
  bool _disposed = false;
  bool _cancelChatRequested = false;
  int _runSerial = 0;

  ConversationManager get _manager => ref.read(conversationManagerProvider);

  @override
  ChatState build() {
    _subscriptionManager = ConversationSubscriptionManager(_manager);
    ref.onDispose(_dispose);
    return const ChatState();
  }

  bool openConversation(String conversationId) {
    if (state.hasActiveAgent || state.isGenerating) {
      _setError('Finish the current response before switching chats.');
      return false;
    }
    if (state.conversationId == conversationId) return true;
    _resetConversation();
    state = ChatState(
      conversationId: conversationId,
      isLoadingConversation: true,
    );
    _subscribeToConversation(conversationId);
    return true;
  }

  bool startNewConversation() {
    if (state.hasActiveAgent || state.isGenerating) {
      _setError('Finish the current response before starting a new chat.');
      return false;
    }
    _resetConversation();
    state = const ChatState();
    return true;
  }

  /// Starts a fresh conversation when the assistant is opened from the global
  /// trigger.
  ///
  /// An in-flight response or agent task is never discarded: while the current
  /// conversation is busy this keeps the existing run and returns `false`, so
  /// reopening the assistant does not interrupt work that is still producing a
  /// result. Unlike [startNewConversation] it never reports an error, because
  /// opening the assistant is not a user mistake.
  bool startNewConversationForAssistant() {
    if (state.isBusy) return false;
    return startNewConversation();
  }

  Future<void> sendMessage(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || state.isBusy) return;

    final resolvedInteraction = await _ensureConversation(trimmed);
    if (resolvedInteraction == null) return;
    final conversationId = resolvedInteraction.conversationId;

    _cancelChatRequested = false;
    final intentOperation = InferenceOperation(
      id: 'intent:$conversationId:${DateTime.now().microsecondsSinceEpoch}',
      kind: InferenceOperationKind.chat,
    );
    _intentOperation = intentOperation;
    state = state.copyWith(isGenerating: true);

    final contextMessages = await _manager.getContextMessages(conversationId);
    if (_disposed || _cancelChatRequested) {
      _intentOperation = null;
      state = state.copyWith(isGenerating: false);
      return;
    }
    final conversationContext = _formatConversationContext(
      contextMessages,
      excludeUserMessageId: resolvedInteraction.userMessageId,
    );
    final registry = ref
        .read(toolRegistryProvider)
        .availableIn(const ToolEnvironment());
    final intent = await AssistantIntentRouter.classify(
      inference: ref.read(inferenceCoordinatorProvider),
      message: trimmed,
      conversationContext: conversationContext,
      pendingIntent: state.pendingIntent,
      availableCapabilities: registry.all.map((tool) => tool.name).toSet(),
      operation: intentOperation,
    );
    _intentOperation = null;
    if (_disposed || _cancelChatRequested) {
      state = state.copyWith(isGenerating: false);
      return;
    }

    final actionable =
        intent.executionAuthorized &&
        (intent.category == AssistantIntentCategory.action ||
            intent.category == AssistantIntentCategory.information ||
            intent.category == AssistantIntentCategory.mixed);
    if (actionable) {
      state = state.copyWith(isGenerating: false, pendingIntent: () => null);
      await startAgentTask(trimmed, existingInteraction: resolvedInteraction);
      return;
    }

    if (intent.category == AssistantIntentCategory.ambiguous ||
        intent.clarificationNeeded) {
      state = state.copyWith(isGenerating: false, pendingIntent: () => intent);
    } else if (intent.negativeOrRejected) {
      state = state.copyWith(isGenerating: false, pendingIntent: () => null);
    } else {
      state = state.copyWith(isGenerating: false, pendingIntent: () => null);
    }

    final assistantMessage = await _manager.startAssistantMessage(
      conversationId,
    );
    final buffer = StreamingMessageBuffer(
      manager: _manager,
      messageId: assistantMessage.id,
    );
    _assistantBuffer = buffer;
    _cancelChatRequested = false;
    _setBusyChat(assistantMessage.id);

    try {
      final context = await _manager.getContextMessages(conversationId);
      if (_disposed || _cancelChatRequested) return;
      final relevantMemories = await _retrieveMemoriesSafely(trimmed);
      if (_disposed || _cancelChatRequested) return;
      final prompt = const ChatPromptBuilder().build(
        context: context,
        userMessage: trimmed,
        relevantMemories: relevantMemories,
        pendingIntent:
            intent.category == AssistantIntentCategory.ambiguous ||
                intent.clarificationNeeded
            ? intent
            : null,
      );
      final operation = InferenceOperation(
        id: 'chat:$conversationId:${DateTime.now().microsecondsSinceEpoch}',
        kind: InferenceOperationKind.chat,
      );
      _chatOperation = operation;
      _generationSubscription = ref
          .read(inferenceCoordinatorProvider)
          .generate(operation: operation, prompt: prompt)
          .listen(
            (token) {
              if (_disposed || _cancelChatRequested) return;
              buffer.append(token);
              state = state.copyWith(streamingContent: () => buffer.content);
            },
            onError: (Object error, StackTrace stackTrace) async {
              if (_disposed) return;
              await buffer.fail();
              if (_disposed) return;
              final message = inferenceFailureMessage(
                classifyInferenceFailure(error),
              );
              state = state.copyWith(
                isGenerating: false,
                streamingMessageId: () => null,
                streamingContent: () => null,
                errorMessage: () => message,
              );
              _assistantBuffer = null;
              _chatOperation = null;
            },
            onDone: () async {
              if (_disposed) return;
              if (_cancelChatRequested) return;
              await buffer.complete();
              if (_disposed) return;
              state = state.copyWith(
                isGenerating: false,
                streamingMessageId: () => null,
                streamingContent: () => null,
              );
              _assistantBuffer = null;
              _chatOperation = null;
            },
            cancelOnError: true,
          );
    } catch (error) {
      await buffer.fail();
      if (_disposed) return;
      final message = inferenceFailureMessage(classifyInferenceFailure(error));
      state = state.copyWith(
        isGenerating: false,
        streamingMessageId: () => null,
        streamingContent: () => null,
        errorMessage: () => message,
      );
      _assistantBuffer = null;
      _chatOperation = null;
    }
  }

  /// Formats bounded completed conversation turns for follow-up Agent Tasks.
  List<String> _formatConversationContext(
    List<ConversationMessage> messages, {
    required String excludeUserMessageId,
  }) {
    const maxTurns = 6;
    const maxCharsPerLine = 300;
    final lines = <String>[];
    for (final message in messages) {
      if (message.id == excludeUserMessageId) continue;
      if (message.status != ConversationMessageStatus.completed) continue;
      final content = message.content.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (content.isEmpty) continue;
      final label = message.role == ConversationRole.user
          ? 'User'
          : 'Assistant';
      final clipped = content.length > maxCharsPerLine
          ? '${content.substring(0, maxCharsPerLine - 3)}...'
          : content;
      lines.add('$label: $clipped');
    }
    if (lines.length <= maxTurns) return lines;
    return lines.sublist(lines.length - maxTurns);
  }

  /// Retrieves relevant memories for a chat turn.
  ///
  /// Degrades to empty memories on transient failures so the user can keep
  /// chatting, logs the failure in debug builds, and rethrows serious SQLite
  /// corruption or integrity errors instead of hiding them.
  Future<List<MemoryHit>> _retrieveMemoriesSafely(String query) async {
    try {
      final retrieved = await ref
          .read(memoryRetrieverProvider)
          .retrieve(query: query);
      return retrieved.memories;
    } on SqliteException catch (error) {
      const integrityCodes = <int>{11, 19, 26}; // CORRUPT, CONSTRAINT, NOTADB
      if (integrityCodes.contains(error.resultCode)) rethrow;
      if (kDebugMode) {
        debugPrint('Memory retrieval degraded in chat: $error');
      }
      return const [];
    } catch (error) {
      if (kDebugMode) {
        debugPrint('Memory retrieval degraded in chat: $error');
      }
      return const [];
    }
  }

  Future<void> cancelChat() async {
    if (!state.isGenerating) return;
    _cancelChatRequested = true;
    final intentOperation = _intentOperation;
    _intentOperation = null;
    if (intentOperation != null) {
      await ref.read(inferenceCoordinatorProvider).cancel(intentOperation);
    }
    final operation = _chatOperation;
    _chatOperation = null;
    if (operation != null) {
      await ref.read(inferenceCoordinatorProvider).cancel(operation);
    }
    await _generationSubscription?.cancel();
    _generationSubscription = null;
    final buffer = _assistantBuffer;
    _assistantBuffer = null;
    if (buffer != null) {
      await buffer.cancel();
    }
    if (_disposed) return;
    state = state.copyWith(
      isGenerating: false,
      streamingMessageId: () => null,
      streamingContent: () => null,
    );
  }

  Future<void> startAgentTask(
    String text, {
    bool enableFilesystem = false,
    ({String conversationId, String userMessageId})? existingInteraction,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || state.isBusy) return;

    final resolvedInteraction =
        existingInteraction ?? await _ensureConversation(trimmed);
    if (resolvedInteraction == null) return;
    final conversationId = resolvedInteraction.conversationId;

    final run = ++_runSerial;
    // Reset the previous run before starting this one so its subscriptions and
    // pending prompts never leak into the new run.
    _resetAgentState();
    final assistantMessage = await _manager.startAssistantMessage(
      conversationId,
    );
    state = state.copyWith(
      isStartingAgent: true,
      errorMessage: () => null,
      agent: AgentTaskSessionState(
        phase: AgentSessionPhase.submitting,
        userRequest: trimmed,
      ),
    );

    try {
      final contextMessages = await _manager.getContextMessages(conversationId);
      final conversationContext = _formatConversationContext(
        contextMessages,
        excludeUserMessageId: resolvedInteraction.userMessageId,
      );
      final result = await ref
          .read(agentCoordinatorProvider)
          .runTask(
            userRequest: trimmed,
            conversationId: conversationId,
            userMessageId: resolvedInteraction.userMessageId,
            assistantMessageId: assistantMessage.id,
            conversationContext: conversationContext,
            enableFilesystem: enableFilesystem,
            onTaskCreated: _handleTaskCreated,
            onUnderstandingConfirmation: _handleUnderstanding,
            onPermissionDecision: _handlePermissionDecision,
          );
      if (_disposed || run != _runSerial) return;
      await _finishAgentRun(
        result,
        run: run,
        assistantMessageId: assistantMessage.id,
      );
    } on AgentTaskStartCancelledException {
      await _finishAgentRun(
        const AgentRunResult(taskId: '', status: AgentTaskStatus.cancelled),
        run: run,
        assistantMessageId: assistantMessage.id,
      );
    } on AgentRunnerBusyException catch (error) {
      await _finishAgentRun(
        AgentRunResult(
          taskId: '',
          status: AgentTaskStatus.failed,
          errorDetails: error.message,
        ),
        run: run,
        assistantMessageId: assistantMessage.id,
      );
    } catch (error) {
      await _finishAgentRun(
        AgentRunResult(
          taskId: state.agent.taskId ?? '',
          status: AgentTaskStatus.failed,
          errorDetails: 'Failed to start task: $error',
        ),
        run: run,
        assistantMessageId: assistantMessage.id,
      );
    }
  }

  Future<void> cancelAgentTask() async {
    if (!state.hasActiveAgent) return;
    final taskId = state.agent.taskId;
    state = state.copyWith(
      pendingIntent: () => null,
      agent: state.agent.copyWith(phase: AgentSessionPhase.cancelling),
    );
    _resolvePendingPromptsAsCancelled();
    await ref
        .read(agentCoordinatorProvider)
        .cancelActiveTask(expectedTaskId: taskId);
  }

  void approveUnderstanding() {
    final completer = _understandingCompleter;
    if (completer == null || completer.isCompleted) return;
    _understandingCompleter = null;
    state = state.copyWith(
      agent: state.agent.copyWith(
        phase: AgentSessionPhase.running,
        proposal: () => null,
      ),
    );
    completer.complete(const UnderstandingDecision.approve());
  }

  void correctUnderstanding(String correction) {
    final trimmed = correction.trim();
    final completer = _understandingCompleter;
    if (trimmed.isEmpty || completer == null || completer.isCompleted) return;
    _understandingCompleter = null;
    state = state.copyWith(
      agent: state.agent.copyWith(
        phase: AgentSessionPhase.submitting,
        proposal: () => null,
      ),
    );
    completer.complete(UnderstandingDecision.correct(trimmed));
  }

  void resolvePermission(ToolPermissionGrant grant) {
    final completer = _permissionCompleter;
    if (completer == null || completer.isCompleted) return;
    _permissionCompleter = null;
    state = state.copyWith(
      agent: state.agent.copyWith(
        phase: AgentSessionPhase.running,
        permissionRequest: () => null,
      ),
    );
    completer.complete(grant);
  }

  void clearError() {
    state = state.copyWith(errorMessage: () => null);
  }

  Future<void> renameConversation(String title) async {
    final id = state.conversationId;
    if (id == null) return;
    await _manager.renameConversation(id, title);
  }

  Future<void> deleteConversation() async {
    final id = state.conversationId;
    if (id == null || state.hasActiveAgent || state.isGenerating) return;
    await _manager.deleteConversation(id);
    startNewConversation();
  }

  Future<({String conversationId, String userMessageId})?> _ensureConversation(
    String text,
  ) async {
    final existing = state.conversationId;
    if (existing != null) {
      try {
        final message = await _manager.saveUserMessage(existing, text);
        return (conversationId: existing, userMessageId: message.id);
      } catch (error) {
        _setError('Could not save the message: $error');
        return null;
      }
    }

    Conversation? conversation;
    String? userMessageId;
    try {
      conversation = await _manager.createConversation();
      final message = await _manager.saveUserMessage(conversation.id, text);
      userMessageId = message.id;
    } catch (error) {
      if (conversation != null) {
        try {
          await _manager.deleteConversation(conversation.id);
        } catch (_) {
          // The draft is already unusable; deleting is best-effort.
        }
      }
      _setError('Could not create the chat: $error');
      return null;
    }

    state = state.copyWith(conversationId: () => conversation!.id);
    _subscribeToConversation(conversation.id);
    return (conversationId: conversation.id, userMessageId: userMessageId);
  }

  void _subscribeToConversation(String conversationId) {
    _subscriptionManager.subscribe(
      conversationId,
      onConversationUpdate: (subscribedId, conversation) {
        if (state.conversationId != null &&
            state.conversationId != subscribedId) {
          return;
        }
        state = state.copyWith(title: () => conversation?.title);
      },
      onMessagesUpdate: (subscribedId, messages) {
        if (_disposed || state.conversationId != subscribedId) return;
        state = state.copyWith(
          messages: messages,
          isLoadingConversation: false,
        );
      },
      onMessagesError: (Object error) {
        if (_disposed) return;
        state = state.copyWith(
          isLoadingConversation: false,
          errorMessage: () => 'Could not load messages: $error',
        );
      },
    );
  }

  void _setBusyChat(String messageId) {
    state = state.copyWith(
      isGenerating: true,
      streamingMessageId: () => messageId,
      streamingContent: () => '',
      errorMessage: () => null,
    );
  }

  void _setError(String message) {
    state = state.copyWith(errorMessage: () => message);
  }

  void _handleTaskCreated(String taskId) {
    if (_disposed) return;
    _resetAgentSubscriptions();
    state = state.copyWith(
      isStartingAgent: false,
      pendingIntent: () => null,
      agent: state.agent.copyWith(
        phase: AgentSessionPhase.running,
        taskId: () => taskId,
      ),
    );

    final tasks = ref.read(agentTaskRepositoryProvider);
    _taskSubscription = tasks.watchById(taskId).listen((task) {
      if (!_isCurrentActiveTask(taskId)) return;
      if (task == null || task.id != state.agent.taskId) return;
      state = state.copyWith(
        agent: state.agent.copyWith(taskStatus: () => task.status),
      );
    });
    _eventSubscription = ref
        .read(agentEventRepositoryProvider)
        .watchForTask(taskId)
        .listen((events) {
          if (!_isCurrentActiveTask(taskId)) return;
          if (events.any((event) => event.taskId != state.agent.taskId)) return;
          state = state.copyWith(agent: state.agent.copyWith(events: events));
        });
    _toolCallSubscription = ref
        .read(agentToolCallDaoProvider)
        .watchForTask(taskId)
        .listen((calls) {
          if (!_isCurrentActiveTask(taskId)) return;
          if (calls.any((call) => call.taskId != state.agent.taskId)) return;
          state = state.copyWith(agent: state.agent.copyWith(toolCalls: calls));
        });
  }

  bool _isCurrentActiveTask(String taskId) =>
      !_disposed && state.agent.phase.isActive && state.agent.taskId == taskId;

  Future<UnderstandingDecision> _handleUnderstanding(
    UnderstandingProposal proposal,
  ) {
    if (_disposed) return Future.value(const UnderstandingDecision.cancel());
    if (_understandingCompleter?.isCompleted ?? false) {
      _understandingCompleter = null;
    }
    final completer = Completer<UnderstandingDecision>();
    _understandingCompleter = completer;
    state = state.copyWith(
      isStartingAgent: false,
      agent: state.agent.copyWith(
        phase: AgentSessionPhase.awaitingUnderstanding,
        proposal: () => proposal,
        errorMessage: () => null,
      ),
    );
    return completer.future;
  }

  Future<ToolPermissionGrant> _handlePermissionDecision(
    ToolPermissionRequest request,
  ) {
    if (_disposed) return Future.value(ToolPermissionGrant.deny);
    if (_permissionCompleter?.isCompleted ?? false) {
      _permissionCompleter = null;
    }
    final completer = Completer<ToolPermissionGrant>();
    _permissionCompleter = completer;
    state = state.copyWith(
      agent: state.agent.copyWith(
        phase: AgentSessionPhase.awaitingPermission,
        permissionRequest: () => request,
      ),
    );
    return completer.future;
  }

  /// Prepares the safe cancellation report without touching UI state.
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
        reasons = await ref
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
    state = state.copyWith(
      isStartingAgent: false,
      agent: state.agent.copyWith(
        phase: phase,
        taskId: () => result.taskId.isEmpty ? null : result.taskId,
        taskStatus: () => result.status,
        finalAnswer: () => result.finalAnswer,
        errorMessage: () => phase == AgentSessionPhase.failed
            ? (result.errorDetails ??
                  'Task ended with status "${result.status}".')
            : null,
        proposal: () => null,
        permissionRequest: () => null,
        cancellationReport: () => report,
      ),
    );
    _resolvePendingPromptsAsCancelled();
    _resetAgentSubscriptions();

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
        content: (content == null || content.isEmpty)
            ? 'Agent task completed.'
            : content,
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
        content: (content == null || content.isEmpty)
            ? state.agent.errorMessage ?? 'Agent task failed.'
            : content,
      );
    }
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

  void _resetAgentState() {
    _resetAgentSubscriptions();
    _resolvePendingPromptsAsCancelled();
    _understandingCompleter = null;
    _permissionCompleter = null;
  }

  void _resetAgentSubscriptions() {
    _taskSubscription?.cancel();
    _eventSubscription?.cancel();
    _toolCallSubscription?.cancel();
    _taskSubscription = null;
    _eventSubscription = null;
    _toolCallSubscription = null;
  }

  void _resetConversation() {
    _generationSubscription?.cancel();
    _generationSubscription = null;
    _chatOperation = null;
    _intentOperation = null;
    _subscriptionManager.cancel();
    _resetAgentSubscriptions();
  }

  void _dispose() {
    _disposed = true;
    _generationSubscription?.cancel();
    _chatOperation = null;
    _intentOperation = null;
    _subscriptionManager.dispose();
    _resetAgentSubscriptions();
    _resolvePendingPromptsAsCancelled();
  }
}

final chatControllerProvider = NotifierProvider<ChatController, ChatState>(
  ChatController.new,
);

final conversationListProvider = StreamProvider.autoDispose<List<Conversation>>(
  (ref) {
    return ref.watch(conversationManagerProvider).watchConversations();
  },
);
