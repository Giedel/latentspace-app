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

  StreamingMessageBuffer? _assistantBuffer;
  InferenceOperation? _chatOperation;
  bool _disposed = false;
  bool _cancelChatRequested = false;
  int _sendSerial = 0;

  ConversationManager get _manager => ref.read(conversationManagerProvider);

  DirectChatSession get _session => ref.read(directChatSessionProvider);

  @override
  ChatState build() {
    _subscriptionManager = ConversationSubscriptionManager(_manager);
    _agentTask = ChatAgentTask(
      ref,
      readState: () => state,
      writeState: (next) => state = next,
    );
    ref.onDispose(_dispose);
    ref.listen(modelLifecycleStateProvider, (_, next) {
      if (next.value?.phase == ModelLifecyclePhase.ready) {
        // Deferred because this can fire before the first state exists.
        scheduleMicrotask(_prepare);
      }
    }, fireImmediately: true);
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
    unawaited(_prepare());
    return true;
  }

  bool startNewConversation() {
    if (state.hasActiveAgent || state.isGenerating) {
      _setError('Finish the current response before starting a new chat.');
      return false;
    }
    _resetConversation();
    state = const ChatState();
    unawaited(_prepare());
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
  /// workspace files.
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

      final context = await _manager.getContextMessages(conversationId);
      if (!_isCurrentSend(sendSerial)) return;
      state = state.copyWith(
        preApprovalProgress: () =>
            PreApprovalProgress.lookingThroughSavedInformation,
      );
      final relevantMemories = await retrieveMemoriesSafely(
        ref.read(memoryRetrieverProvider),
        trimmed,
      );
      if (!_isCurrentSend(sendSerial)) return;
      var session = _session;
      if (enableFilesystem) {
        session.reset();
        await session.cancelPreparation();
        if (!_isCurrentSend(sendSerial)) return;
        session = ref.read(fileChatSessionProvider)..reset();
      }
      buffer = StreamingMessageBuffer(
        manager: _manager,
        messageId: assistantMessage.id,
      );
      if (!session.isStarted) {
        session.start(DirectChatSession.historyFrom(context));
      }
      unawaited(
        _answer(
          session,
          buffer,
          sendSerial,
          message: typed,
          attachment: attachment,
          interaction: resolvedInteraction,
          memories: relevantMemories,
          enableFilesystem: enableFilesystem,
        ),
      );
    } catch (error, stackTrace) {
      developer.log(
        'Could not prepare the answer.',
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
      if (!_isCurrentSend(sendSerial) &&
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
      if (_isCurrentSend(sendSerial) && buffer == null && state.isGenerating) {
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
  Future<void> _answer(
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
        if (enableFilesystem) unawaited(_prepare());
        return;
      }
      await buffer.release();
      if (!_isCurrentSend(sendSerial)) return;
      _assistantBuffer = null;
      _chatOperation = null;
      final written = buffer.content.trim();
      await _runTask(
        message,
        interaction: interaction,
        assistantMessageId: buffer.messageId,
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
      unawaited(_prepare());
    }
  }

  /// Lets the model read its instruction and this chat before the next message.
  ///
  /// Only saves time, so a failure is logged and the next message still works.
  Future<void> _prepare() async {
    if (_disposed || !ref.read(inferenceCoordinatorProvider).isModelLoaded) {
      return;
    }
    final sendSerial = _sendSerial;
    final conversationId = state.conversationId;
    try {
      final session = _session;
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

  Future<void> cancelChat() async {
    if (!state.isGenerating) return;
    final cancellationSerial = ++_sendSerial;
    _cancelChatRequested = true;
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

    if (chatOperation != null) {
      try {
        await ref.read(inferenceCoordinatorProvider).cancel(chatOperation);
      } catch (error, stackTrace) {
        recordCancellationFailure(error, stackTrace);
      }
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

  /// Carries out what the model asked for, as one Agent Task.
  Future<void> _runTask(
    String request, {
    required ({String conversationId, String userMessageId}) interaction,
    required String assistantMessageId,
    required ActionSession actions,
    required bool enableFilesystem,
    required String introduction,
  }) async {
    _session.reset();
    final completed = await _agentTask.run(
      request,
      interaction: interaction,
      assistantMessageId: assistantMessageId,
      actions: actions,
      enableFilesystem: enableFilesystem,
      introduction: introduction,
    );
    // A lookup leaves the conversation as it was, so the next message can
    // continue it at once.
    final continuation = actions.continuation;
    if (completed && !enableFilesystem && continuation != null) {
      _session.start(continuation);
    }
    unawaited(_prepare());
  }

  Future<void> cancelAgentTask() => _agentTask.cancel();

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
    _session.reset();
    _chatOperation = null;
    _subscriptionManager.cancel();
    _agentTask.stopWatching();
  }

  void _dispose() {
    _disposed = true;
    _sendSerial++;
    _chatOperation = null;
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
