import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/conversations/conversation_manager.dart';
import 'package:latentspace/core/database/app_database.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late ConversationManager manager;

  setUp(() async {
    database = createTestDatabase();
    manager = ConversationManager(database.conversationDao);
  });

  tearDown(() async {
    await database.close();
  });

  group('ConversationDao message deletion', () {
    test('removes only the requested message', () async {
      final conversation = await manager.createConversation();
      final first = await manager.saveUserMessage(conversation.id, 'first');
      final second = await manager.saveUserMessage(conversation.id, 'second');

      expect(await database.conversationDao.deleteMessageById(first.id), 1);
      expect(await database.conversationDao.findMessageById(first.id), isNull);
      expect(
        await database.conversationDao.findMessageById(second.id),
        isNotNull,
      );
      expect(await database.conversationDao.deleteMessageById('missing'), 0);
    });
  });
}
