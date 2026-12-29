import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ai/agent/attached_text.dart';
import '../../../core/ai/agent/gateway/action_session.dart';
import '../../../core/ai/agent/agent_runner_models.dart';
import '../../../core/ai/runtime/inference_coordinator.dart';
import '../../../core/ai/runtime/inference_failure.dart';
import '../../../core/ai/runtime/model_lifecycle/model_lifecycle_state.dart';
import '../../../core/conversations/conversation_manager.dart';
import '../../../core/database/app_database.dart';
import '../../../core/database/database_providers.dart';
import '../../../core/navigation/app_navigation_gateway.dart';
import '../../../core/memory/memory_models.dart';
import '../../../core/services/service_providers.dart';
import '../../agent/models/agent_task_session_state.dart';
import '../services/assistant_intent.dart';
import '../services/assistant_intent_router.dart';
import '../../../core/ai/agent/tools/agent_tool.dart';
import '../services/chat_prompt_builder.dart';
import '../services/conversation_subscription_manager.dart';
import '../services/action_introduction.dart';
import '../services/direct_chat_session.dart';
import '../models/chat_state.dart';
import '../services/chat_context.dart';
import 'chat_agent_task.dart';

/// Owns unified Chat state: normal local-model messages and Agent Task runs.
///
/// The notifier is not auto-disposed so an in-flight task or response survives
/// navigating away from Chat.
class ChatController extends Notifier<ChatState> {
  late final ConversationSubscriptionManager _subscriptionManager;
  late final ChatAgentTask _agentTask;
  StreamSubscription<String>? _generationSubscription;

  StreamingMessageBuffer? _assistantBuffer;
  InferenceOperation? _chatOperation;
  InferenceOperation? _intentOperation;
  bool _disposed = false;
  bool _cancelChatRequested = false;
  int _sendSerial = 0;

  ConversationManager get _manager => ref.read(conversationManagerProvider);

  /// A voice conversation is going on.
  bool _isSpoken = false;

  /// Null while messages still go through the intent router. Sorting each
  /// message first takes too long for a conversation, so that never does.
  DirectChatSession? get _directChat =>
      _isSpoken || ref.read(directChatEnabledProvider)
      ? ref.read(directChatSessionProvider)
      : null;

  @override
  ChatState build() {
    _subscriptionManager = ConversationSubscriptionManager(_manager);
    _agentTask = ChatAgentTask(
      ref,
      readState: () => state,
      writeState: (next) => state = next,
    );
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

  /// Answers as in a conversation, briefly and as soon as possible, until it is
  /// called again with false. Permission rules stay the same.
  void setSpoken({required bool isSpoken}) {
    if (_isSpoken == isSpoken) return;
    // What the session read ahead may be older than the saved chat.
    _directChat?.reset();
    _isSpoken = isSpoken;
    _directChat?.reset();
    if (isSpoken && !state.isBusy) unawaited(_prepareDirectChat());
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
  ///
  /// The text of [attachment] is never saved. The saved message only names the
  /// file, so a chat that is opened again no longer knows what was in it.
  Future<void> sendMessage(
    String text, {
    bool enableFilesystem = false,
    AttachedText? attachment,
  }) async {
    final typed = text.trim();
    if (typed.isEmpty || state.isBusy) return;
    final trimmed = attachment?.describe(typed) ?? typed;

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
      final conversationContext = formatConversationContext(
        context,
        excludeUserMessageId: resolvedInteraction.userMessageId,
      );
      state = state.copyWith(
        preApprovalProgress: () =>
            PreApprovalProgress.lookingThroughSavedInformation,
      );
      final relevantMemories = await retrieveMemoriesSafely(
        ref.read(memoryRetrieverProvider),
        trimmed,
      );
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
            message: typed,
            attachment: attachment,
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
        hasAttachment: attachment != null,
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
          memorySnapshot: freezeMemorySnapshot(relevantMemories),
          attachment: attachment,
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
      // The router has not read an attached file, so it cannot answer about it.
      if (attachment == null &&
          !intent.isSafeFallback &&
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
        attachment: attachment,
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
    required AttachedText? attachment,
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
          attachment: attachment,
          isSpoken: _isSpoken,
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

  /// With [keepsAnswer], what was written so far stays part of the chat, for a
  /// user who interrupts to say something about it.
  Future<void> cancelChat({bool keepsAnswer = false}) async {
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
        if (keepsAnswer && buffer.content.trim().isNotEmpty) {
          buffer.append('…');
          await buffer.complete();
          // It may have read the chat again before this answer was saved.
          _directChat?.reset();
        } else {
          await buffer.cancel();
        }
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
    AttachedText? attachment,
    ActionSession? actions,
    String introduction = '',
  }) async {
    if (_directChat != null && actions == null) {
      return sendMessage(
        text,
        enableFilesystem: enableFilesystem,
        attachment: attachment,
      );
    }
    final typed = text.trim();
    if (typed.isEmpty || (state.isBusy && existingInteraction == null)) {
      return;
    }
    // A message that was handed over already names the file.
    final trimmed = existingInteraction == null
        ? attachment?.describe(typed) ?? typed
        : typed;

    final resolvedInteraction =
        existingInteraction ?? await _ensureConversation(trimmed);
    if (resolvedInteraction == null) return;

    _directChat?.reset();
    final completed = await _agentTask.run(
      trimmed,
      interaction: resolvedInteraction,
      isHandedOver: existingInteraction != null,
      existingAssistantMessageId: existingAssistantMessageId,
      memorySnapshot: memorySnapshot,
      attachment: attachment,
      actions: actions,
      enableFilesystem: enableFilesystem,
      introduction: introduction,
    );
    // A lookup leaves the conversation as it was, so the next message can
    // continue it at once.
    final continuation = actions?.continuation;
    if (completed && !enableFilesystem && continuation != null) {
      _directChat?.start(continuation);
    }
    unawaited(_prepareDirectChat());
  }

  Future<void> cancelAgentTask() => _agentTask.cancel();

  void approveUnderstanding() => _agentTask.approveUnderstanding();

  void correctUnderstanding(String correction) =>
      _agentTask.correctUnderstanding(correction);

  void resolvePermission(ToolPermissionGrant grant) =>
      _agentTask.resolvePermission(grant);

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

  void _resetConversation() {
    _sendSerial++;
    _directChat?.reset();
    _generationSubscription?.cancel();
    _generationSubscription = null;
    _chatOperation = null;
    _intentOperation = null;
    _subscriptionManager.cancel();
    _agentTask.stopWatching();
  }

  void _dispose() {
    _disposed = true;
    _sendSerial++;
    _generationSubscription?.cancel();
    _chatOperation = null;
    _intentOperation = null;
    _subscriptionManager.dispose();
    _agentTask.dispose();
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
