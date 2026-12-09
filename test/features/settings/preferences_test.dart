import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/constants/preference_keys.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';
import 'package:latentspace/core/preferences/app_preferences.dart';
import 'package:latentspace/features/settings/controllers/text_scale_controller.dart';
import 'package:latentspace/features/settings/controllers/theme_controller.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/counting_settings_repository.dart';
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
    test('preview updates state immediately without writing to storage', () {
      final database = createTestDatabase();
      addTearDown(database.close);
      final repository = CountingSettingsRepository(database.settingsDao);
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(textScaleControllerProvider), 1.0);

      final controller = container.read(textScaleControllerProvider.notifier);
      controller.previewScale(1.21);
      controller.previewScale(1.37);

      expect(container.read(textScaleControllerProvider), 1.35);
      expect(repository.writes, 0);
    });

    test('commit persists only the final value once', () async {
      final database = createTestDatabase();
      addTearDown(database.close);
      final repository = CountingSettingsRepository(database.settingsDao);
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);

      final controller = container.read(textScaleControllerProvider.notifier);
      controller.previewScale(1.1);
      controller.previewScale(1.2);
      controller.previewScale(1.3);
      expect(repository.writes, 0);

      await controller.commitScale();

      expect(repository.writes, 1);
      expect(
        await repository.getString(PreferenceKeys.textScale),
        '1.30',
      );

      await controller.commitScale();
      expect(repository.writes, 1);
    });

    test('commit without changes does not write', () async {
      final database = createTestDatabase();
      addTearDown(database.close);
      final repository = CountingSettingsRepository(database.settingsDao);
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);

      await container.read(textScaleControllerProvider.notifier).commitScale();

      expect(repository.writes, 0);
    });

    test('reopening loads the persisted value', () async {
      final database = createTestDatabase();
      addTearDown(database.close);
      final repository = CountingSettingsRepository(database.settingsDao);
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);

      final controller = container.read(textScaleControllerProvider.notifier);
      controller.previewScale(1.3);
      await controller.commitScale();

      final preferences = await AppPreferences.load(repository);
      expect(preferences.textScale, 1.3);

      final reopened = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsRepositoryProvider.overrideWithValue(repository),
          textScaleControllerProvider.overrideWith(
            () => TextScaleController(initial: preferences.textScale),
          ),
        ],
      );
      addTearDown(reopened.dispose);

      expect(reopened.read(textScaleControllerProvider), 1.3);
    });

    test('theme and text scale persist independently', () async {
      final database = createTestDatabase();
      addTearDown(database.close);
      final repository = CountingSettingsRepository(database.settingsDao);
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(themeModeControllerProvider.notifier)
          .setMode(ThemeMode.light);
      final textController = container.read(textScaleControllerProvider.notifier);
      textController.previewScale(1.2);
      await textController.commitScale();

      expect(
        await repository.getString(PreferenceKeys.themeMode),
        ThemeMode.light.name,
      );
      expect(
        await repository.getString(PreferenceKeys.textScale),
        '1.20',
      );
      expect(container.read(themeModeControllerProvider), ThemeMode.light);
      expect(container.read(textScaleControllerProvider), 1.2);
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
