import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException;

import '../../../core/ai/agent/gateway/action_session.dart';
import '../../../core/ai/agent/agent_coordinator.dart';
import '../../../core/ai/agent/agent_response.dart';
import '../../../core/ai/agent/agent_runner_models.dart';
import '../../../core/ai/agent/agent_status.dart';
import '../../../core/ai/runtime/inference_coordinator.dart';
import '../../../core/ai/runtime/inference_failure.dart';
import '../../../core/ai/runtime/model_lifecycle/model_lifecycle_state.dart';
import '../../../core/cancellation/cancellation_cleanup_result.dart';
import '../../../core/cancellation/cancellation_report_reason.dart';
import '../../../core/conversations/conversation_manager.dart';
import '../../../core/conversations/conversation_status.dart';
import '../../../core/database/app_database.dart';
import '../../../core/database/database_providers.dart';
import '../../../core/navigation/app_navigation_gateway.dart';
import '../../../core/memory/memory_models.dart';
import '../../../core/services/service_providers.dart';
import '../../agent/models/agent_task_session_state.dart';
import '../../agent/models/cancellation_report.dart';
import '../services/assistant_intent.dart';
import '../services/assistant_intent_router.dart';
import '../../../core/ai/agent/tools/agent_tool.dart';
import '../services/chat_prompt_builder.dart';
import '../services/conversation_subscription_manager.dart';
import '../services/action_introduction.dart';
import '../services/direct_chat_session.dart';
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
  int _sendSerial = 0;

  ConversationManager get _manager => ref.read(conversationManagerProvider);

  /// Null while messages still go through the intent router.
  DirectChatSession? get _directChat => ref.read(directChatEnabledProvider)
      ? ref.read(directChatSessionProvider)
      : null;

  @override
  ChatState build() {
    _subscriptionManager = ConversationSubscriptionManager(_manager);
    ref.onDispose(_dispose);
    if (ref.read(directChatEnabledProvider)) {
      ref.listen(modelLifecycleStateProvider, (_, next) {
        if (next.value?.phase == ModelLifecyclePhase.ready) {
          // Deferred because this can fire before the first state exists.
          scheduleMicrotask(_prepareDirectChat);
        }
      }, fireImmediately: true);
    }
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
    unawaited(_prepareDirectChat());
    return true;
  }

  bool startNewConversation() {
    if (state.hasActiveAgent || state.isGenerating) {
      _setError('Finish the current response before starting a new chat.');
      return false;
    }
    _resetConversation();
    state = const ChatState();
    unawaited(_prepareDirectChat());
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

  /// With [enableFilesystem], the user allowed this one message to use
  /// workspace files. Only direct chat supports that here.
  Future<void> sendMessage(String text, {bool enableFilesystem = false}) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || state.isBusy) return;

    _cancelChatRequested = false;
    final sendSerial = ++_sendSerial;
    state = state.copyWith(isGenerating: true, preApprovalProgress: () => null);
    final preflightStopwatch = Stopwatch()..start();
    InferenceOperation? intentOperation;
    var handedOff = false;
    StreamingMessageBuffer? buffer;
    String? assistantMessageId;
    var assistantMessageFinalized = false;
    try {
      final resolvedInteraction = await _ensureConversation(
        trimmed,
        sendSerial: sendSerial,
      );
      if (resolvedInteraction == null || !_isCurrentSend(sendSerial)) return;
      final conversationId = resolvedInteraction.conversationId;
      final assistantMessage = await _manager.startAssistantMessage(
        conversationId,
      );
      assistantMessageId = assistantMessage.id;
      if (!_isCurrentSend(sendSerial)) {
        await _manager.cancelAssistantMessage(
          assistantMessage.id,
          content: 'Response cancelled.',
        );
        assistantMessageFinalized = true;
        return;
      }
      intentOperation = InferenceOperation(
        id: 'intent:$conversationId:${DateTime.now().microsecondsSinceEpoch}',
        kind: InferenceOperationKind.chat,
      );
      _intentOperation = intentOperation;

      final context = await _manager.getContextMessages(conversationId);
      if (!_isCurrentSend(sendSerial)) return;
      final conversationContext = _formatConversationContext(
        context,
        excludeUserMessageId: resolvedInteraction.userMessageId,
      );
      state = state.copyWith(
        preApprovalProgress: () =>
            PreApprovalProgress.lookingThroughSavedInformation,
      );
      final relevantMemories = await _retrieveMemoriesSafely(trimmed);
      if (!_isCurrentSend(sendSerial)) return;
      var directChat = _directChat;
      if (directChat != null) {
        if (enableFilesystem) {
          directChat.reset();
          await directChat.cancelPreparation();
          if (!_isCurrentSend(sendSerial)) return;
          directChat = ref.read(fileChatSessionProvider)..reset();
        }
        final directBuffer = buffer = StreamingMessageBuffer(
          manager: _manager,
          messageId: assistantMessage.id,
        );
        if (!directChat.isStarted) {
          directChat.start(DirectChatSession.historyFrom(context));
        }
        unawaited(
          _answerDirectly(
            directChat,
            directBuffer,
            sendSerial,
            message: trimmed,
            interaction: resolvedInteraction,
            memories: relevantMemories,
            enableFilesystem: enableFilesystem,
          ),
        );
        return;
      }
      state = state.copyWith(
        preApprovalProgress: () =>
            PreApprovalProgress.checkingAvailableFeatures,
      );
      final registry = ref
          .read(toolRegistryProvider)
          .availableIn(const ToolEnvironment());
      final currentView = ref.read(appNavigationGatewayProvider).currentView;
      final budget = ref.read(inferenceInputBudgetProvider);
      final knowledge = ref
          .read(applicationKnowledgeRetrieverProvider)
          .retrieve(
            query: trimmed,
            availableTools: registry.all.map((tool) => tool.name).toSet(),
            currentDestination: currentView.destination,
          );
      if (!_isCurrentSend(sendSerial)) return;

      state = state.copyWith(
        preApprovalProgress: () => PreApprovalProgress.understandingRequest,
      );
      final intent = await AssistantIntentRouter.classify(
        inference: ref.read(inferenceCoordinatorProvider),
        message: trimmed,
        conversationContext: conversationContext,
        pendingIntent: state.pendingIntent,
        availableTools: registry.all,
        relevantMemories: relevantMemories,
        operation: intentOperation,
        budget: budget,
        currentView: currentView,
        applicationKnowledge: knowledge,
      );
      if (!_isCurrentSend(sendSerial)) return;
      state = state.copyWith(preApprovalProgress: () => null);
      _intentOperation = null;

      final actionable =
          intent.executionAuthorized &&
          (intent.category == AssistantIntentCategory.action ||
              intent.category == AssistantIntentCategory.information ||
              intent.category == AssistantIntentCategory.mixed);
      if (actionable) {
        state = state.copyWith(pendingIntent: () => null);
        handedOff = true;
        await startAgentTask(
          trimmed,
          existingInteraction: resolvedInteraction,
          existingAssistantMessageId: assistantMessage.id,
          memorySnapshot: _freezeMemorySnapshot(relevantMemories),
        );
        return;
      }

      final pendingIntent =
          intent.category == AssistantIntentCategory.ambiguous ||
              intent.clarificationNeeded
          ? intent
          : null;
      state = state.copyWith(pendingIntent: () => pendingIntent);

      final classifiedResponse = intent.response?.trim();
      if (!intent.isSafeFallback &&
          classifiedResponse != null &&
          classifiedResponse.isNotEmpty) {
        final assistantBuffer = StreamingMessageBuffer(
          manager: _manager,
          messageId: assistantMessage.id,
        );
        buffer = assistantBuffer;
        _assistantBuffer = assistantBuffer;
        state = state.copyWith(
          streamingMessageId: () => assistantMessage.id,
          streamingContent: () => classifiedResponse,
          errorMessage: () => null,
          preApprovalProgress: () => null,
        );
        assistantBuffer.append(classifiedResponse);
        await _finalizeChatStream(assistantBuffer, sendSerial);
        return;
      }

      final assistantBuffer = StreamingMessageBuffer(
        manager: _manager,
        messageId: assistantMessage.id,
      );
      buffer = assistantBuffer;
      _assistantBuffer = assistantBuffer;
      state = state.copyWith(
        streamingMessageId: () => assistantMessage.id,
        streamingContent: () => '',
        errorMessage: () => null,
      );
      final promptResult = const ChatPromptBuilder().buildWithBudget(
        context: context,
        userMessage: trimmed,
        relevantMemories: relevantMemories,
        pendingIntent: pendingIntent ?? (intent.isSafeFallback ? intent : null),
        budget: budget,
        applicationKnowledge: knowledge,
        currentView: currentView,
      );
      final prompt = promptResult.prompt;
      if (prompt == null) {
        throw const InferenceFailureException(
          InferenceFailureKind.contextLimit,
        );
      }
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
              if (!_isCurrentSend(sendSerial)) return;
              assistantBuffer.append(token);
              state = state.copyWith(
                streamingContent: () => assistantBuffer.content,
              );
            },
            onError: (Object error, StackTrace stackTrace) async {
              await _finalizeChatStream(
                assistantBuffer,
                sendSerial,
                inferenceError: error,
                errorStackTrace: stackTrace,
              );
            },
            onDone: () async {
              await _finalizeChatStream(assistantBuffer, sendSerial);
            },
            cancelOnError: true,
          );
    } catch (error, stackTrace) {
      developer.log(
        'Chat preflight or handoff failed.',
        name: 'ChatController',
        error: error,
        stackTrace: stackTrace,
      );
      if (buffer != null) {
        await _finalizeChatStream(
          buffer,
          sendSerial,
          inferenceError: error,
          errorStackTrace: stackTrace,
        );
        return;
      }
      if (!_isCurrentSend(sendSerial)) return;
      final message = inferenceFailureMessage(classifyInferenceFailure(error));
      if (assistantMessageId != null && buffer == null) {
        try {
          await _manager.failAssistantMessage(
            assistantMessageId,
            content: message,
          );
          assistantMessageFinalized = true;
        } catch (finalizeError, finalizeStackTrace) {
          developer.log(
            'Could not persist the failed preflight response.',
            name: 'ChatController',
            error: finalizeError,
            stackTrace: finalizeStackTrace,
          );
        }
      }
      state = state.copyWith(
        isGenerating: false,
        streamingMessageId: () => null,
        streamingContent: () => null,
        preApprovalProgress: () => null,
        errorMessage: () => message,
      );
      _assistantBuffer = null;
      _chatOperation = null;
    } finally {
      preflightStopwatch.stop();
      developer.log(
        'Intent preflight completed in '
        '${preflightStopwatch.elapsedMilliseconds} ms.',
        name: 'ChatController',
      );
      if (identical(_intentOperation, intentOperation)) {
        _intentOperation = null;
      }
      if (!_isCurrentSend(sendSerial) &&
          !handedOff &&
          buffer == null &&
          assistantMessageId != null &&
          !assistantMessageFinalized) {
        try {
          await _manager.cancelAssistantMessage(
            assistantMessageId,
            content: 'Response cancelled.',
          );
        } catch (error, stackTrace) {
          developer.log(
            'Could not persist the cancelled preflight response.',
            name: 'ChatController',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }
      if (_isCurrentSend(sendSerial) &&
          !handedOff &&
          _chatOperation == null &&
          state.isGenerating) {
        state = state.copyWith(
          isGenerating: false,
          streamingMessageId: () => null,
          streamingContent: () => null,
          preApprovalProgress: () => null,
        );
      }
    }
  }

  /// Streams the model's answer, or hands the message to an Agent Task when
  /// the model asks for app data.
  Future<void> _answerDirectly(
    DirectChatSession session,
    StreamingMessageBuffer buffer,
    int sendSerial, {
    required String message,
    required ({String conversationId, String userMessageId}) interaction,
    required List<MemoryHit> memories,
    required bool enableFilesystem,
  }) async {
    final operation = InferenceOperation(
      id:
          'chat:${interaction.conversationId}:'
          '${DateTime.now().microsecondsSinceEpoch}',
      kind: InferenceOperationKind.chat,
    );
    _chatOperation = operation;
    _assistantBuffer = buffer;
    state = state.copyWith(
      // The last request's activity does not belong to this answer.
      agent: const AgentTaskSessionState(),
      streamingMessageId: () => buffer.messageId,
      streamingContent: () => '',
      errorMessage: () => null,
      preApprovalProgress: () => PreApprovalProgress.thinking,
    );
    try {
      final actions = await session.answer(
        operation: operation,
        message: message,
        context: DirectChatSession.describeContext(
          now: DateTime.now(),
          page: ref.read(appNavigationGatewayProvider).currentView.destination,
          memories: memories,
        ),
        onText: (text) {
          if (!_isCurrentSend(sendSerial)) return;
          buffer.append(text);
          state = state.copyWith(
            streamingContent: () => buffer.content,
            preApprovalProgress: () => null,
          );
        },
      );
      if (!_isCurrentSend(sendSerial)) return;
      if (actions == null) {
        await _finalizeChatStream(buffer, sendSerial);
        if (enableFilesystem) unawaited(_prepareDirectChat());
        return;
      }
      await buffer.release();
      if (!_isCurrentSend(sendSerial)) return;
      _assistantBuffer = null;
      _chatOperation = null;
      final written = buffer.content.trim();
      await startAgentTask(
        message,
        existingInteraction: interaction,
        existingAssistantMessageId: buffer.messageId,
        actions: actions,
        enableFilesystem: enableFilesystem,
        introduction: written.isNotEmpty
            ? written
            : actions.assistantReply ?? introduceActions(actions),
      );
    } catch (error, stackTrace) {
      await _finalizeChatStream(
        buffer,
        sendSerial,
        inferenceError: error,
        errorStackTrace: stackTrace,
      );
      unawaited(_prepareDirectChat());
    }
  }

  /// Lets the model read its instruction and this chat before the next message.
  ///
  /// Only saves time, so a failure is logged and the next message still works.
  Future<void> _prepareDirectChat() async {
    if (_disposed) return;
    final session = _directChat;
    if (session == null ||
        !ref.read(inferenceCoordinatorProvider).isModelLoaded) {
      return;
    }
    final sendSerial = _sendSerial;
    final conversationId = state.conversationId;
    try {
      if (!session.isStarted) {
        final messages = conversationId == null
            ? const <ConversationMessage>[]
            : await _manager.getContextMessages(conversationId);
        if (_disposed ||
            sendSerial != _sendSerial ||
            conversationId != state.conversationId) {
          return;
        }
        session.start(DirectChatSession.historyFrom(messages));
      }
      await session.prepare();
    } on InferenceCancelledException {
      // Replaced by a newer preparation.
    } catch (error, stackTrace) {
      developer.log(
        'Could not prepare the chat model ahead of time.',
        name: 'ChatController',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _finalizeChatStream(
    StreamingMessageBuffer buffer,
    int sendSerial, {
    Object? inferenceError,
    StackTrace? errorStackTrace,
  }) async {
    if (!_isCurrentSend(sendSerial)) return;
    if (inferenceError != null) {
      developer.log(
        'Chat inference failed.',
        name: 'ChatController',
        error: inferenceError,
        stackTrace: errorStackTrace,
      );
    }
    String? errorMessage = inferenceError == null
        ? null
        : inferenceFailureMessage(classifyInferenceFailure(inferenceError));
    try {
      if (inferenceError == null) {
        await buffer.complete();
      } else {
        await buffer.fail();
      }
    } catch (error, stackTrace) {
      developer.log(
        'Could not persist the assistant response status.',
        name: 'ChatController',
        error: error,
        stackTrace: stackTrace,
      );
      errorMessage = 'Could not save the assistant response.';
      if (inferenceError == null) {
        try {
          await _manager.failAssistantMessage(
            buffer.messageId,
            content: errorMessage,
          );
        } catch (failureError, failureStackTrace) {
          developer.log(
            'Could not persist the failed assistant response.',
            name: 'ChatController',
            error: failureError,
            stackTrace: failureStackTrace,
          );
        }
      }
    }
    if (!_isCurrentSend(sendSerial)) return;
    state = state.copyWith(
      isGenerating: false,
      streamingMessageId: () => null,
      streamingContent: () => null,
      preApprovalProgress: () => null,
      errorMessage: errorMessage == null ? null : () => errorMessage,
    );
    _assistantBuffer = null;
    _chatOperation = null;
  }

  bool _isCurrentSend(int sendSerial) =>
      !_disposed && !_cancelChatRequested && _sendSerial == sendSerial;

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
    final cancellationSerial = ++_sendSerial;
    _cancelChatRequested = true;
    final intentOperation = _intentOperation;
    _intentOperation = null;
    final chatOperation = _chatOperation;
    _chatOperation = null;
    Object? cancellationFailure;

    void recordCancellationFailure(Object error, StackTrace stackTrace) {
      cancellationFailure ??= error;
      developer.log(
        'Could not stop chat inference cleanly.',
        name: 'ChatController',
        error: error,
        stackTrace: stackTrace,
      );
    }

    if (intentOperation != null) {
      try {
        await ref.read(inferenceCoordinatorProvider).cancel(intentOperation);
      } catch (error, stackTrace) {
        recordCancellationFailure(error, stackTrace);
      }
    }
    if (chatOperation != null) {
      try {
        await ref.read(inferenceCoordinatorProvider).cancel(chatOperation);
      } catch (error, stackTrace) {
        recordCancellationFailure(error, stackTrace);
      }
    }
    final generationSubscription = _generationSubscription;
    _generationSubscription = null;
    try {
      await generationSubscription?.cancel();
    } catch (error, stackTrace) {
      recordCancellationFailure(error, stackTrace);
    }
    final buffer = _assistantBuffer;
    _assistantBuffer = null;
    if (buffer != null) {
      try {
        await buffer.cancel();
      } catch (error, stackTrace) {
        recordCancellationFailure(error, stackTrace);
      }
    }
    if (_disposed || cancellationSerial != _sendSerial) return;
    state = state.copyWith(
      isGenerating: false,
      streamingMessageId: () => null,
      streamingContent: () => null,
      preApprovalProgress: () => null,
      errorMessage: cancellationFailure == null
          ? null
          : () => 'Could not stop the response cleanly. Please try again.',
    );
  }

  Future<void> startAgentTask(
    String text, {
    bool enableFilesystem = false,
    ({String conversationId, String userMessageId})? existingInteraction,
    String? existingAssistantMessageId,
    List<MemoryHit>? memorySnapshot,
    ActionSession? actions,
    String introduction = '',
  }) async {
    if (_directChat != null && actions == null) {
      return sendMessage(text, enableFilesystem: enableFilesystem);
    }
    final trimmed = text.trim();
    if (trimmed.isEmpty || (state.isBusy && existingInteraction == null)) {
      return;
    }

    final resolvedInteraction =
        existingInteraction ?? await _ensureConversation(trimmed);
    if (resolvedInteraction == null) return;
    final conversationId = resolvedInteraction.conversationId;

    final run = ++_runSerial;
    _directChat?.reset();
    // Reset the previous run before starting this one so its subscriptions and
    // pending prompts never leak into the new run.
    _resetAgentState();
    state = state.copyWith(
      isGenerating: existingInteraction != null,
      isStartingAgent: true,
      errorMessage: () => null,
      pendingIntent: () => null,
      preApprovalProgress: () => null,
      agent: AgentTaskSessionState(
        phase: AgentSessionPhase.submitting,
        userRequest: trimmed,
        messageId: existingAssistantMessageId,
        introduction: introduction,
      ),
    );
    actions?.introduction = introduction;
    actions?.onText = (text) {
      if (_disposed || run != _runSerial) return;
      state = state.copyWith(
        streamingMessageId: () => existingAssistantMessageId,
        streamingContent: () => _joinReply(introduction, text),
      );
    };
    actions?.onText?.call('');

    String? assistantMessageId;
    try {
      final messageId =
          existingAssistantMessageId ??
          (await _manager.startAssistantMessage(conversationId)).id;
      assistantMessageId = messageId;
      state = state.copyWith(agent: state.agent.copyWith(messageId: messageId));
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
            assistantMessageId: messageId,
            conversationContext: conversationContext,
            memorySnapshot: memorySnapshot,
            actions: actions,
            enableFilesystem: enableFilesystem,
            onTaskCreated: _handleTaskCreated,
            onUnderstandingConfirmation: _handleUnderstanding,
            onPermissionDecision: _handlePermissionDecision,
          );
      if (_disposed || run != _runSerial) return;
      await _finishAgentRun(
        result,
        run: run,
        assistantMessageId: messageId,
        introduction: introduction,
      );
    } on AgentTaskStartCancelledException {
      if (assistantMessageId != null) {
        await _finishAgentRun(
          const AgentRunResult(taskId: '', status: AgentTaskStatus.cancelled),
          run: run,
          assistantMessageId: assistantMessageId,
        );
      }
    } on AgentRunnerBusyException catch (error) {
      if (assistantMessageId != null) {
        await _finishAgentRun(
          AgentRunResult(
            taskId: '',
            status: AgentTaskStatus.failed,
            errorDetails: error.message,
          ),
          run: run,
          assistantMessageId: assistantMessageId,
        );
      }
    } catch (error) {
      if (assistantMessageId != null) {
        await _finishAgentRun(
          AgentRunResult(
            taskId: state.agent.taskId ?? '',
            status: AgentTaskStatus.failed,
            errorDetails: 'Failed to start task: $error',
          ),
          run: run,
          assistantMessageId: assistantMessageId,
        );
      } else if (!_disposed && run == _runSerial) {
        state = state.copyWith(
          isStartingAgent: false,
          agent: state.agent.copyWith(
            phase: AgentSessionPhase.failed,
            errorMessage: () => 'Failed to start task: $error',
          ),
        );
      }
    }
    // A lookup leaves the conversation as it was, so the next message can
    // continue it at once.
    final continuation = actions?.continuation;
    if (!_disposed &&
        run == _runSerial &&
        !enableFilesystem &&
        continuation != null &&
        state.agent.phase == AgentSessionPhase.completed) {
      _directChat?.start(continuation);
    }
    unawaited(_prepareDirectChat());
  }

  List<MemoryHit> _freezeMemorySnapshot(List<MemoryHit> memories) =>
      List<MemoryHit>.unmodifiable(
        memories.map(
          (memory) => MemoryHit(
            item: memory.item,
            tags: List<String>.unmodifiable(memory.tags),
            links: List<MemoryLink>.unmodifiable(memory.links),
          ),
        ),
      );

  /// What the assistant said it would do, followed by the outcome.
  static String _joinReply(String introduction, String text) => [
    if (introduction.isNotEmpty) introduction,
    if (text.trim().isNotEmpty) text.trim(),
  ].join('\n\n');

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
    String text, {
    int? sendSerial,
  }) async {
    final existing = state.conversationId;
    if (existing != null) {
      try {
        final message = await _manager.saveUserMessage(existing, text);
        if (sendSerial != null && !_isCurrentSend(sendSerial)) return null;
        return (conversationId: existing, userMessageId: message.id);
      } catch (error) {
        if (sendSerial == null || _isCurrentSend(sendSerial)) {
          _setError('Could not save the message: $error');
        }
        return null;
      }
    }

    Conversation? conversation;
    String? userMessageId;
    try {
      conversation = await _manager.createConversation();
      final message = await _manager.saveUserMessage(conversation.id, text);
      userMessageId = message.id;
      if (sendSerial != null && !_isCurrentSend(sendSerial)) {
        await _manager.deleteConversation(conversation.id);
        return null;
      }
    } catch (error) {
      if (conversation != null) {
        try {
          await _manager.deleteConversation(conversation.id);
        } catch (_) {
          // The draft is already unusable; deleting is best-effort.
        }
      }
      if (sendSerial == null || _isCurrentSend(sendSerial)) {
        _setError('Could not create the chat: $error');
      }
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

  void _setError(String message) {
    state = state.copyWith(errorMessage: () => message);
  }

  void _handleTaskCreated(String taskId) {
    if (_disposed) return;
    _resetAgentSubscriptions();
    state = state.copyWith(
      isGenerating: false,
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
      isGenerating: false,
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
    state = state.copyWith(
      isGenerating: false,
      isStartingAgent: false,
      streamingMessageId: () => null,
      streamingContent: () => null,
      agent: answeredWithoutTask
          ? const AgentTaskSessionState()
          : state.agent.copyWith(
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
              ? state.agent.errorMessage ?? 'Agent task failed.'
              : content,
        ),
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
    _sendSerial++;
    _directChat?.reset();
    _generationSubscription?.cancel();
    _generationSubscription = null;
    _chatOperation = null;
    _intentOperation = null;
    _subscriptionManager.cancel();
    _resetAgentSubscriptions();
  }

  void _dispose() {
    _disposed = true;
    _sendSerial++;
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
