import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/preference_keys.dart';
import '../../../core/database/database_providers.dart';

/// Persisted application theme mode (System, Light, Dark).
///
/// The initial value is normally injected during app startup from
/// [AppPreferences]. Changes are written through the existing settings store.
class ThemeController extends Notifier<ThemeMode> {
  ThemeController({this.initial = ThemeMode.system});

  final ThemeMode initial;

  @override
  ThemeMode build() => initial;

  /// Applies the saved value after the startup screen has rendered.
  void applyStartupPreference(ThemeMode mode) {
    if (state != mode) state = mode;
  }

  Future<void> setMode(ThemeMode mode) async {
    if (mode == state) return;
    state = mode;
    try {
      await ref
          .read(settingsRepositoryProvider)
          .setString(PreferenceKeys.themeMode, mode.name);
    } catch (error) {
      debugPrint('Failed to persist theme mode: $error');
    }
  }
}

final themeModeControllerProvider =
    NotifierProvider<ThemeController, ThemeMode>(ThemeController.new);
