import 'package:material_ui/material_ui.dart';

/// Colours that tell things apart, such as events or spending categories.
///
/// They carry no meaning of their own, so a name or label always goes with
/// them. Each one has at least 3:1 contrast with every page surface.
@immutable
class AppCategoryColors {
  const AppCategoryColors._({
    required this.lavender,
    required this.teal,
    required this.amber,
    required this.rose,
    required this.blue,
    required this.slate,
  });

  static const light = AppCategoryColors._(
    lavender: Color(0xFF6B4FA0),
    teal: Color(0xFF1E7E57),
    amber: Color(0xFFB36F02),
    rose: Color(0xFFB5476B),
    blue: Color(0xFF3B6FB6),
    slate: Color(0xFF64748B),
  );

  static const dark = AppCategoryColors._(
    lavender: Color(0xFFCBB2FF),
    teal: Color(0xFF6EE7B7),
    amber: Color(0xFFFBBF24),
    rose: Color(0xFFF472B6),
    blue: Color(0xFF93C5FD),
    slate: Color(0xFF94A3B8),
  );

  static AppCategoryColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;

  final Color lavender;
  final Color teal;
  final Color amber;
  final Color rose;
  final Color blue;
  final Color slate;

  /// In a fixed order, so the same place always has the same colour. The
  /// neutral one is last.
  List<Color> get all => [lavender, teal, amber, rose, blue, slate];

  /// A quiet background in [color].
  static Color tint(Color color) => color.withValues(alpha: 0.14);
}
