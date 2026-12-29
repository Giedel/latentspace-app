import 'package:flutter/services.dart';

/// The two touch responses the app uses.
///
/// Call them after the action succeeded, so the hand never feels a success
/// that did not happen. Devices without a vibration motor ignore them.
abstract final class AppHaptics {
  /// Something was completed, saved or restored.
  static Future<void> success() => HapticFeedback.lightImpact();

  /// Something was deleted.
  static Future<void> deleted() => HapticFeedback.mediumImpact();
}
