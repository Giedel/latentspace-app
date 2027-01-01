import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ai/agent/agent_conversation.dart';
import '../../../core/ai/agent/attached_text.dart';
import '../../../core/ai/agent/agent_runner_models.dart';
import '../../../core/ai/runtime/inference_coordinator.dart';
import '../../../core/ai/runtime/inference_failure.dart';
import '../../../core/ai/runtime/model_lifecycle/model_lifecycle_state.dart';
import '../../../core/conversations/conversation_manager.dart';
import '../../../core/database/app_database.dart';
import '../../../core/database/database_providers.dart';
import '../../../core/navigation/app_navigation_gateway.dart';
import '../../../core/services/service_providers.dart';
import '../services/conversation_subscription_manager.dart';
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

  bool _disposed = false;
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

    final sendSerial = ++_sendSerial;
    state = state.copyWith(isGenerating: true, preApprovalProgress: () => null);
    var isHandedOver = false;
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
      if (!session.isStarted) {
        session.start(DirectChatSession.historyFrom(context));
      }
      final conversation = session.open(
        message: typed,
        context: DirectChatSession.describeContext(
          now: DateTime.now(),
          page: ref.read(appNavigationGatewayProvider).currentView.destination,
          memories: relevantMemories,
          attachment: attachment,
        ),
      );
      isHandedOver = true;
      unawaited(
        _answer(
          typed,
          interaction: resolvedInteraction,
          assistantMessageId: assistantMessage.id,
          conversation: conversation,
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
      if (!_isCurrentSend(sendSerial)) return;
      final message = inferenceFailureMessage(classifyInferenceFailure(error));
      if (assistantMessageId != null) {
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
    } finally {
      if (!_isCurrentSend(sendSerial) &&
          !isHandedOver &&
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
      if (_isCurrentSend(sendSerial) && !isHandedOver && state.isGenerating) {
        state = state.copyWith(
          isGenerating: false,
          streamingMessageId: () => null,
          streamingContent: () => null,
          preApprovalProgress: () => null,
        );
      }
    }
  }

  /// Has the message answered, and keeps the conversation for the next one.
  Future<void> _answer(
    String request, {
    required ({String conversationId, String userMessageId}) interaction,
    required String assistantMessageId,
    required AgentConversation conversation,
    required bool enableFilesystem,
  }) async {
    final completed = await _agentTask.run(
      request,
      interaction: interaction,
      assistantMessageId: assistantMessageId,
      conversation: conversation,
      enableFilesystem: enableFilesystem,
    );
    if (_disposed) return;
    final continuation = conversation.continuation;
    final canContinue =
        completed && !enableFilesystem && continuation != null;
    if (canContinue) _session.start(continuation);
    // After an answer in one turn the engine still has all of it, so there is
    // nothing to read ahead.
    if (!canContinue || conversation.turns > 1) await _prepare();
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

  bool _isCurrentSend(int sendSerial) =>
      !_disposed && _sendSerial == sendSerial;

  /// Stops the current message, whatever it is doing.
  Future<void> stop() async {
    if (_agentTask.isRunning) return _agentTask.stop();
    if (!state.isGenerating) return;
    // Still being prepared: [sendMessage] notices and marks it cancelled.
    _sendSerial++;
    state = state.copyWith(
      isGenerating: false,
      streamingMessageId: () => null,
      streamingContent: () => null,
      preApprovalProgress: () => null,
    );
  }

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
    _subscriptionManager.cancel();
    _agentTask.stopWatching();
  }

  void _dispose() {
    _disposed = true;
    _sendSerial++;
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
