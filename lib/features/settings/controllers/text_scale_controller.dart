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
    : _initial = TextScaleLimits.normalize(initial),
      _persisted = TextScaleLimits.normalize(initial);

  final double _initial;
  double _persisted;

  @override
  double build() => _initial;

  /// Applies the saved value before the interactive shell is revealed.
  void applyStartupPreference(double value) {
    final normalized = TextScaleLimits.normalize(value);
    _persisted = normalized;
    if (state != normalized) state = normalized;
  }

  /// Updates the in-memory value so the preview updates immediately while the
  /// user moves the slider, without writing to the database.
  void previewScale(double value) {
    final normalized = TextScaleLimits.normalize(value);
    if (normalized == state) return;
    state = normalized;
  }

  /// Persists the current value. Call when the user finishes adjusting the
  /// slider so intermediate preview values are not written.
  Future<void> commitScale() async {
    final value = state;
    if (value == _persisted) return;
    try {
      await ref
          .read(settingsRepositoryProvider)
          .setString(PreferenceKeys.textScale, value.toStringAsFixed(2));
      _persisted = value;
    } catch (error) {
      debugPrint('Failed to persist text scale: $error');
    }
  }
}

final textScaleControllerProvider =
    NotifierProvider<TextScaleController, double>(TextScaleController.new);
