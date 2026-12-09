import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/preference_keys.dart';
import '../../../core/constants/ui_limits.dart';
import '../../../core/database/database_providers.dart';

/// Persisted user text-scale multiplier.
///
/// The value is clamped and snapped by [TextScaleLimits] before being applied
/// or stored. The initial value is normally injected during app startup.
class TextScaleController extends Notifier<double> {
  TextScaleController({double initial = TextScaleLimits.defaultValue})
      : _initial = TextScaleLimits.normalize(initial);

  final double _initial;

  @override
  double build() => _initial;

  Future<void> setScale(double value) async {
    final normalized = TextScaleLimits.normalize(value);
    if (normalized == state) return;
    state = normalized;
    try {
      await ref.read(settingsRepositoryProvider).setString(
            PreferenceKeys.textScale,
            normalized.toStringAsFixed(2),
          );
    } catch (error) {
      debugPrint('Failed to persist text scale: $error');
    }
  }
}

final textScaleControllerProvider =
    NotifierProvider<TextScaleController, double>(TextScaleController.new);
