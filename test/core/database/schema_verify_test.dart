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

  test('database opens and conversationDao available', () async {
    final dao = database.conversationDao;
    expect(dao, isNotNull);
  });
}
