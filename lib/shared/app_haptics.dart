import 'package:flutter/services.dart';

/// The touch responses the app uses.
///
/// Call [success] and [deleted] after the action succeeded, so the hand never
/// feels a success that did not happen. Devices without a vibration motor ignore them.
abstract final class AppHaptics {
  /// Something was completed, saved or restored.
  static Future<void> success() => HapticFeedback.lightImpact();

  /// The microphone was switched on or off.
  static Future<void> listening() => HapticFeedback.selectionClick();

  /// Something was deleted.
  static Future<void> deleted() => HapticFeedback.mediumImpact();
}
