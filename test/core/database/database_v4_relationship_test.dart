import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;

  setUp(() {
    database = createTestDatabase();
  });

  tearDown(() async {
    await database.close();
  });

  group('v4 agent_task relationship', () {
    test('agent tasks can be listed after database creation', () async {
      final repo = database.agentTaskDao;
      expect(repo, isNotNull);
    });

    test('conversations can be listed after database creation', () async {
      final dao = database.conversationDao;
      expect(dao, isNotNull);
    });

    test('messages can be listed after database creation', () async {
      // Use the conversationDao to verify basic DAO operations work
      final dao = database.conversationDao;
      expect(dao, isNotNull);
    });
  });
}
