import 'package:material_ui/material_ui.dart';

/// Applies a user text-size multiplier on top of a platform [TextScaler].
///
/// [scale] delegates to [base] first, so the platform's own scaling curve
/// (including Android's non-linear accessibility scaling) is preserved, then
/// multiplies the result by [multiplier].
@immutable
class MultiplierTextScaler extends TextScaler {
  const MultiplierTextScaler(this.base, this.multiplier)
      : assert(multiplier >= 0);

  final TextScaler base;
  final double multiplier;

  @override
  double scale(double fontSize) => base.scale(fontSize) * multiplier;

  @override
  double get textScaleFactor => base.scale(1.0) * multiplier;

  @override
  bool operator ==(Object other) =>
      other is MultiplierTextScaler &&
      other.base == base &&
      other.multiplier == multiplier;

  @override
  int get hashCode => Object.hash(base, multiplier);

  @override
  String toString() => 'MultiplierTextScaler($base, ${multiplier}x)';
}

/// Returns the effective text scaler for the app.
///
/// A neutral multiplier (1.0) returns [platform] unchanged so the platform's
/// scaler and its equality are preserved exactly. Any other multiplier wraps
/// the platform scaler with [MultiplierTextScaler].
TextScaler applyUserTextScale(TextScaler platform, double multiplier) {
  if (multiplier == 1.0) return platform;
  return MultiplierTextScaler(platform, multiplier);
}
