import 'package:material_ui/material_ui.dart';

/// Shared design tokens for spacing, radii, motion, elevation, and sizes.
///
/// One scale per concern keeps the shell, assistant, and pages visually
/// consistent instead of scattering magic numbers across widgets.
abstract final class AppSpacing {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 48;
}

/// Cohesive corner-radius scale. Large surfaces use the larger steps; small
/// controls use the smaller steps so nothing looks nearly square.
abstract final class AppRadius {
  static const double xs = 6;
  static const double sm = 10;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 28;
  static const double pill = 999;
}

/// Responsive breakpoints expressed in logical pixels.
abstract final class AppBreakpoints {
  /// At or above this width the shell switches from a bottom bar to a rail.
  static const double medium = 600;

  /// At or above this width content is centered at [AppSizes.maxContentWidth].
  static const double wide = 1000;
}

/// Motion tokens. Animations reinforce an interaction rather than delay it.
abstract final class AppMotion {
  static const Duration fast = Duration(milliseconds: 120);
  static const Duration base = Duration(milliseconds: 200);
  static const Duration slow = Duration(milliseconds: 320);
  static const Duration sheet = Duration(milliseconds: 260);

  static const Curve standard = Curves.easeOutCubic;
  static const Curve emphasized = Curves.easeOutQuart;
  static const Curve exit = Curves.easeInCubic;
}

/// Soft elevation presets used instead of hard borders.
abstract final class AppElevation {
  static const List<BoxShadow> soft = [
    BoxShadow(color: Color(0x14000000), blurRadius: 12, offset: Offset(0, 4)),
  ];

  static const List<BoxShadow> floating = [
    BoxShadow(color: Color(0x1F000000), blurRadius: 24, offset: Offset(0, 12)),
  ];

  static const List<BoxShadow> sheet = [
    BoxShadow(color: Color(0x29000000), blurRadius: 36, offset: Offset(0, -10)),
  ];
}

abstract final class AppSizes {
  /// Height of the compact bottom navigation bar row.
  static const double navigationBarHeight = 64;

  /// Maximum content width on wide layouts for comfortable reading.
  static const double maxContentWidth = 960;

  /// Maximum width of the assistant sheet on wide layouts.
  static const double assistantSheetMaxWidth = 760;

  /// Number of recent tasks shown on the dashboard.
  static const int recentTaskLimit = 3;

  /// Icon size for the reusable [EmptyState] illustration.
  static const double emptyStateIconSize = 32;

  /// Thickness of hairline dividers and separators.
  static const double hairline = 1;

  static const double iconSm = 16;
  static const double iconMd = 20;
  static const double iconLg = 24;
}

abstract final class AppTextSizes {
  static const double caption = 11;
  static const double body = 14;
  static const double appBarTitle = 19;
}
