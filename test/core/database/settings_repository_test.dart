import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late SettingsRepository repository;

  setUp(() {
    database = createTestDatabase();
    repository = SettingsRepository(database.settingsDao);
  });

  tearDown(() async {
    await database.close();
  });

  group('SettingsRepository', () {
    test('stores and reads string values', () async {
      await repository.setString('theme', 'dark');
      expect(await repository.getString('theme'), 'dark');
      expect(await repository.getString('missing'), isNull);
    });

    test('overwrites an existing key', () async {
      await repository.setString('theme', 'dark');
      await repository.setString('theme', 'light');
      expect(await repository.getString('theme'), 'light');
      expect(await repository.getAll(), {'theme': 'light'});
    });

    test('stores boolean values', () async {
      await repository.setBool('notifications', true);
      expect(await repository.getBool('notifications'), isTrue);
      await repository.setBool('notifications', false);
      expect(await repository.getBool('notifications'), isFalse);
      expect(await repository.getBool('missing'), isNull);
    });

    test('removes a key', () async {
      await repository.setString('theme', 'dark');
      expect(await repository.remove('theme'), 1);
      expect(await repository.getString('theme'), isNull);
    });
  });
}
