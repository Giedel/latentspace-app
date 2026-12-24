import 'dart:async';

import '../../../core/conversations/conversation_manager.dart';
import '../../../core/database/app_database.dart';

/// Manages Drift stream subscriptions for the currently open conversation.
///
/// Scoped strictly to conversation metadata and message streams; inference
/// generation state and cancellation flags stay on [ChatController].
class ConversationSubscriptionManager {
  ConversationSubscriptionManager(this._manager);

  final ConversationManager _manager;
  StreamSubscription<Conversation?>? _conversationSubscription;
  StreamSubscription<List<ConversationMessage>>? _messageSubscription;
  bool _disposed = false;

  /// Subscribes to metadata and messages for [conversationId].
  ///
  /// Cancels any existing conversation subscriptions first. Callbacks receive
  /// the captured [conversationId] so callers can guard against stale events
  /// without conflating deleted conversations (`null`) with ID mismatches.
  void subscribe(
    String conversationId, {
    required void Function(String conversationId, Conversation? conversation)
    onConversationUpdate,
    required void Function(
      String conversationId,
      List<ConversationMessage> messages,
    )
    onMessagesUpdate,
    required void Function(Object error) onMessagesError,
  }) {
    if (_disposed) return;
    cancel();

    _conversationSubscription = _manager.watchById(conversationId).listen((
      conversation,
    ) {
      if (_disposed) return;
      onConversationUpdate(conversationId, conversation);
    });

    _messageSubscription = _manager
        .watchMessages(conversationId)
        .listen(
          (messages) {
            if (_disposed) return;
            onMessagesUpdate(conversationId, messages);
          },
          onError: (Object error) {
            if (_disposed) return;
            onMessagesError(error);
          },
        );
  }

  /// Cancels the active conversation and message subscriptions.
  void cancel() {
    _conversationSubscription?.cancel();
    _messageSubscription?.cancel();
    _conversationSubscription = null;
    _messageSubscription = null;
  }

  /// Permanently disposes this manager and cancels active subscriptions.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    cancel();
  }
}
