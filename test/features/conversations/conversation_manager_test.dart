import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';

import '../../helpers/test_database.dart';

import 'package:latentspace/core/conversations/conversation_manager.dart';

void main() {
  late AppDatabase database;
  late ConversationManager manager;

  setUp(() {
    database = createTestDatabase();
    manager = ConversationManager(database.conversationDao);
  });

  tearDown(() async {
    await database.close();
  });

  group('Conversation Manager basic operations', () {
    test('manager can be constructed', () {
      expect(manager, isNotNull);
    });

    test('listConversations returns a list', () async {
      final convs = await manager.listConversations();
      expect(convs, isA<List<dynamic>>());
    });

    test('createConversation creates a conversation', () async {
      final conv = await manager.createConversation(title: 'Test Chat');
      expect(conv, isNotNull);
      expect(conv.title, 'Test Chat');
    });

    test('createConversation with null title', () async {
      final conv = await manager.createConversation(title: null);
      expect(conv, isNotNull);
    });

    test('renameConversation works', () async {
      // First create a conversation
      final conv = await manager.createConversation(title: 'Old Name');
      // Then rename it
      await manager.renameConversation(conv.id, 'New Name');
      // Verify the title changed
      final updated = await database.conversationDao.findById(conv.id);
      expect(updated?.title, 'New Name');
    });

    test('deleteConversation soft-deletes', () async {
      final conv = await manager.createConversation(title: 'To Be Deleted');
      await manager.deleteConversation(conv.id);
      // After deletion, the conversation should still be findable (soft delete)
      final restored = await database.conversationDao.findById(conv.id);
      // Depending on Dao implementation, findById may return deleted conversations
      expect(restored, isNotNull);
    });
  });
}
