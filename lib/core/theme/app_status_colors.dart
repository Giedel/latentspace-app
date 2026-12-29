import 'package:material_ui/material_ui.dart';

/// Colours that carry a meaning, for the light and the dark theme.
///
/// Each one is readable as text (at least 4.5:1) on every page surface and on
/// its own soft tint, as used by `StatusChip`.
@immutable
class AppStatusColors extends ThemeExtension<AppStatusColors> {
  const AppStatusColors({
    required this.success,
    required this.warning,
    required this.danger,
    required this.info,
    required this.neutral,
  });

  static const light = AppStatusColors(
    success: Color(0xFF1B6B3A),
    warning: Color(0xFF8A4B00),
    danger: Color(0xFFB3261E),
    info: Color(0xFF2F5DA8),
    neutral: Color(0xFF5F5B66),
  );

  static const dark = AppStatusColors(
    success: Color(0xFF8FD6A4),
    warning: Color(0xFFFFB870),
    danger: Color(0xFFFFB4AB),
    info: Color(0xFFAFC6FF),
    neutral: Color(0xFFC9C4D0),
  );

  /// The colours of the current theme.
  static AppStatusColors of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<AppStatusColors>() ??
        (theme.brightness == Brightness.dark ? dark : light);
  }

  /// Finished as intended.
  final Color success;

  /// Needs a look, but nothing is broken.
  final Color warning;

  /// Failed or destructive.
  final Color danger;

  /// In progress.
  final Color info;

  /// Neither good nor bad.
  final Color neutral;

  @override
  AppStatusColors copyWith({
    Color? success,
    Color? warning,
    Color? danger,
    Color? info,
    Color? neutral,
  }) => AppStatusColors(
    success: success ?? this.success,
    warning: warning ?? this.warning,
    danger: danger ?? this.danger,
    info: info ?? this.info,
    neutral: neutral ?? this.neutral,
  );

  @override
  AppStatusColors lerp(AppStatusColors? other, double t) {
    if (other == null) return this;
    return AppStatusColors(
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      info: Color.lerp(info, other.info, t)!,
      neutral: Color.lerp(neutral, other.neutral, t)!,
    );
  }
}
