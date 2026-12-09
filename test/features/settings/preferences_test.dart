import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/constants/preference_keys.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';
import 'package:latentspace/core/preferences/app_preferences.dart';
import 'package:latentspace/features/settings/controllers/text_scale_controller.dart';
import 'package:latentspace/features/settings/controllers/theme_controller.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_database.dart';

void main() {
  group('ThemeController', () {
    test('defaults to system and persists changes', () async {
      final database = createTestDatabase();
      addTearDown(database.close);
      final container = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(database)],
      );
      addTearDown(container.dispose);

      expect(container.read(themeModeControllerProvider), ThemeMode.system);

      await container
          .read(themeModeControllerProvider.notifier)
          .setMode(ThemeMode.dark);

      expect(container.read(themeModeControllerProvider), ThemeMode.dark);
      final repository = container.read(settingsRepositoryProvider);
      expect(
        await repository.getString(PreferenceKeys.themeMode),
        ThemeMode.dark.name,
      );
    });
  });

  group('TextScaleController', () {
    test('clamps, snaps, and persists the text scale', () async {
      final database = createTestDatabase();
      addTearDown(database.close);
      final container = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(database)],
      );
      addTearDown(container.dispose);

      expect(container.read(textScaleControllerProvider), 1.0);

      await container
          .read(textScaleControllerProvider.notifier)
          .setScale(1.21);

      expect(container.read(textScaleControllerProvider), 1.2);
      final repository = container.read(settingsRepositoryProvider);
      expect(
        await repository.getString(PreferenceKeys.textScale),
        '1.20',
      );
    });
  });

  group('AppPreferences', () {
    test('loads persisted values', () async {
      final database = createTestDatabase();
      addTearDown(database.close);
      final repository = SettingsRepository(database.settingsDao);
      await repository.setString(PreferenceKeys.themeMode, 'light');
      await repository.setString(PreferenceKeys.textScale, '1.25');

      final preferences = await AppPreferences.load(repository);

      expect(preferences.themeMode, ThemeMode.light);
      expect(preferences.textScale, 1.25);
    });

    test('falls back to defaults for invalid values', () async {
      final database = createTestDatabase();
      addTearDown(database.close);
      final repository = SettingsRepository(database.settingsDao);
      await repository.setString(PreferenceKeys.themeMode, 'bogus');
      await repository.setString(PreferenceKeys.textScale, '9.0');

      final preferences = await AppPreferences.load(repository);

      expect(preferences.themeMode, ThemeMode.system);
      expect(preferences.textScale, 1.0);
    });
  });
}
