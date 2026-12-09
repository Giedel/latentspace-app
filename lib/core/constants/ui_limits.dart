/// Bounds for the user-adjustable application text scale.
///
/// The scale is a multiplier applied on top of the platform text scaling so
/// the user can make all app text larger or smaller within safe limits.
abstract final class TextScaleLimits {
  static const double min = 0.8;
  static const double max = 1.4;
  static const double step = 0.05;
  static const double defaultValue = 1.0;

  /// Number of discrete steps between [min] and [max].
  static int get divisions => ((max - min) / step).round();

  /// Clamps [value] into range and snaps it to the nearest [step].
  static double normalize(double value) {
    final clamped = value.clamp(min, max);
    final steps = (clamped / step).round();
    return double.parse((steps * step).toStringAsFixed(2));
  }

  /// Whether [value] is a valid normalized scale value.
  static bool isValid(double value) => value >= min && value <= max;
}
