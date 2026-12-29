import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/conversations/conversation_manager.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/features/chat/services/conversation_subscription_manager.dart';

void main() {
  late AppDatabase db;
  late ConversationManager conversations;
  late ConversationSubscriptionManager manager;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    conversations = ConversationManager(db.conversationDao);
    manager = ConversationSubscriptionManager(conversations);
  });

  tearDown(() async {
    manager.dispose();
    await db.close();
  });

  test(
    'subscribe delivers conversation and messages with captured id',
    () async {
      final conversation = await conversations.createConversation(
        title: 'Initial title',
      );
      await conversations.saveUserMessage(conversation.id, 'Hello');

      final seenTitle = Completer<String?>();
      final seenMessages = Completer<List<ConversationMessage>>();
      String? titleConversationId;
      String? messagesConversationId;

      manager.subscribe(
        conversation.id,
        onConversationUpdate: (id, value) {
          if (!seenTitle.isCompleted) {
            titleConversationId = id;
            seenTitle.complete(value?.title);
          }
        },
        onMessagesUpdate: (id, messages) {
          if (!seenMessages.isCompleted && messages.isNotEmpty) {
            messagesConversationId = id;
            seenMessages.complete(messages);
          }
        },
        onMessagesError: (_) {},
      );

      expect(await seenTitle.future, 'Initial title');
      expect(titleConversationId, conversation.id);
      expect((await seenMessages.future).single.content, 'Hello');
      expect(messagesConversationId, conversation.id);
    },
  );

  test('resubscribe cancels previous conversation subscription', () async {
    final first = await conversations.createConversation(title: 'First');
    final second = await conversations.createConversation(title: 'Second');
    final receivedIds = <String>[];

    manager.subscribe(
      first.id,
      onConversationUpdate: (id, _) => receivedIds.add(id),
      onMessagesUpdate: (_, _) {},
      onMessagesError: (_) {},
    );
    manager.subscribe(
      second.id,
      onConversationUpdate: (id, _) => receivedIds.add(id),
      onMessagesUpdate: (_, _) {},
      onMessagesError: (_) {},
    );

    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(receivedIds, isNot(contains(first.id)));
    expect(receivedIds, contains(second.id));
  });

  test('dispose ignores later subscribe calls', () async {
    final conversation = await conversations.createConversation(title: 'Gone');
    var calls = 0;

    manager.dispose();
    manager.subscribe(
      conversation.id,
      onConversationUpdate: (_, _) => calls++,
      onMessagesUpdate: (_, _) => calls++,
      onMessagesError: (_) => calls++,
    );

    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(calls, 0);
  });

  test(
    'forwards message stream errors and suppresses them after dispose',
    () async {
      final errorController =
          StreamController<List<ConversationMessage>>.broadcast();
      final fakeManager = _ErroringConversationManager(
        db.conversationDao,
        messagesStream: errorController.stream,
      );
      final errorManager = ConversationSubscriptionManager(fakeManager);
      addTearDown(() async {
        errorManager.dispose();
        await errorController.close();
      });
      final errors = <Object>[];

      errorManager.subscribe(
        'conv-1',
        onConversationUpdate: (_, _) {},
        onMessagesUpdate: (_, _) {},
        onMessagesError: errors.add,
      );

      final firstError = StateError('stream failed');
      errorController.addError(firstError);
      await Future<void>.delayed(Duration.zero);
      expect(errors, [firstError]);
      expect(errorController.hasListener, isTrue);

      errorManager.dispose();
      expect(errorController.hasListener, isFalse);

      errorController.addError(StateError('after dispose'));
      await Future<void>.delayed(Duration.zero);
      expect(errors, [firstError]);
    },
  );
}

class _ErroringConversationManager extends ConversationManager {
  _ErroringConversationManager(super.dao, {required this.messagesStream});

  final Stream<List<ConversationMessage>> messagesStream;

  @override
  Stream<Conversation?> watchById(String conversationId) =>
      const Stream<Conversation?>.empty();

  @override
  Stream<List<ConversationMessage>> watchMessages(String conversationId) =>
      messagesStream;
}
