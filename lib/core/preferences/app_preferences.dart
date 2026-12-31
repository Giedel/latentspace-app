import 'package:material_ui/material_ui.dart';

import '../constants/preference_keys.dart';
import '../constants/ui_limits.dart';
import '../database/repositories/settings_repository.dart';
import '../finance/money.dart';

/// Immutable snapshot of user preferences loaded before the app starts.
///
/// Loading preferences up front lets the very first frame use the saved theme
/// and text scale instead of flashing the defaults.
class AppPreferences {
  const AppPreferences({
    required this.themeMode,
    required this.textScale,
    required this.defaultCurrency,
  });

  final ThemeMode themeMode;
  final double textScale;
  final String defaultCurrency;

  static const ThemeMode defaultThemeMode = ThemeMode.system;
  static const double defaultTextScale = TextScaleLimits.defaultValue;
  static const String fallbackCurrency = 'USD';

  static const AppPreferences defaults = AppPreferences(
    themeMode: defaultThemeMode,
    textScale: defaultTextScale,
    defaultCurrency: fallbackCurrency,
  );

  /// Reads persisted preferences, falling back to defaults on any failure so
  /// startup is never blocked by a settings problem.
  static Future<AppPreferences> load(SettingsRepository repository) async {
    try {
      final values = await repository.getAll();
      return AppPreferences(
        themeMode: _parseThemeMode(values[PreferenceKeys.themeMode]),
        textScale: _parseTextScale(values[PreferenceKeys.textScale]),
        defaultCurrency: _parseCurrency(values[PreferenceKeys.defaultCurrency]),
      );
    } catch (error) {
      return defaults;
    }
  }

  static ThemeMode _parseThemeMode(String? raw) {
    if (raw == null) return defaultThemeMode;
    for (final mode in ThemeMode.values) {
      if (mode.name == raw) return mode;
    }
    return defaultThemeMode;
  }

  static double _parseTextScale(String? raw) {
    if (raw == null) return defaultTextScale;
    final parsed = double.tryParse(raw);
    if (parsed == null || !TextScaleLimits.isValid(parsed)) {
      return defaultTextScale;
    }
    return TextScaleLimits.normalize(parsed);
  }

  static String _parseCurrency(String? raw) {
    if (raw == null) return fallbackCurrency;
    final upper = raw.trim().toUpperCase();
    return Money.isWellFormedCurrency(upper) ? upper : fallbackCurrency;
  }
}
