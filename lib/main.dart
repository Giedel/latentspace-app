import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/database/app_database.dart';
import 'core/database/database_providers.dart';
import 'core/database/repositories/settings_repository.dart';
import 'core/preferences/app_preferences.dart';
import 'features/settings/controllers/text_scale_controller.dart';
import 'features/settings/controllers/theme_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Open the database once and hand it to Riverpod, then load saved
  // preferences so the first frame already uses the user's theme and text size.
  final database = AppDatabase.open();
  final preferences = await AppPreferences.load(
    SettingsRepository(database.settingsDao),
  );

  runApp(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        themeModeControllerProvider.overrideWith(
          () => ThemeController(initial: preferences.themeMode),
        ),
        textScaleControllerProvider.overrideWith(
          () => TextScaleController(initial: preferences.textScale),
        ),
      ],
      child: const LatentSpaceApp(),
    ),
  );
}
