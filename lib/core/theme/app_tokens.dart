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
  static const double huge = 64;
}

/// Cohesive corner-radius scale. The redesign leans on generous, soft curves;
/// small controls still keep a comfortable rounding instead of sharp corners.
abstract final class AppRadius {
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 40;
  static const double pill = 999;
}

/// Responsive breakpoints expressed in logical pixels.
abstract final class AppBreakpoints {
  /// At or above this width the shell switches from a bottom bar to a rail.
  static const double medium = 600;

  /// At or above this width a page can show two panes. Single-column content
  /// is centered at [AppSizes.maxContentWidth].
  static const double wide = 1000;
}

/// Motion tokens. Animations reinforce an interaction rather than delay it.
abstract final class AppMotion {
  static const Duration instant = Duration(milliseconds: 90);
  static const Duration fast = Duration(milliseconds: 160);
  static const Duration base = Duration(milliseconds: 240);
  static const Duration slow = Duration(milliseconds: 380);
  static const Duration sheet = Duration(milliseconds: 320);

  /// Half of one breath of a loading placeholder.
  static const Duration pulse = Duration(milliseconds: 900);

  static const Curve standard = Curves.easeOutCubic;
  static const Curve emphasized = Curves.easeOutQuart;
  static const Curve entrance = Curves.easeOutCubic;
  static const Curve exit = Curves.easeInCubic;
}

/// Soft elevation presets used instead of hard borders.
abstract final class AppElevation {
  /// Barely-there lift for quiet surfaces.
  static const List<BoxShadow> hairline = [
    BoxShadow(color: Color(0x0D000000), blurRadius: 2, offset: Offset(0, 1)),
  ];

  /// Default lift for floating cards and capsules.
  static const List<BoxShadow> soft = [
    BoxShadow(color: Color(0x14000000), blurRadius: 18, offset: Offset(0, 6)),
  ];

  /// Gentle lift shown while a mouse pointer hovers an interactive surface.
  static const List<BoxShadow> hover = [
    BoxShadow(color: Color(0x1A000000), blurRadius: 24, offset: Offset(0, 10)),
  ];

  /// Strong lift for the assistant sheet and navigation.
  static const List<BoxShadow> floating = [
    BoxShadow(color: Color(0x1F000000), blurRadius: 32, offset: Offset(0, 16)),
  ];
}

/// See-through surfaces that float over scrolling content.
abstract final class AppGlass {
  /// How strongly the content behind the surface is blurred.
  static const double blur = 20;

  /// Low enough to see content pass behind, high enough to keep icons clear.
  static const double lightOpacity = 0.58;
  static const double darkOpacity = 0.5;
}

abstract final class AppSizes {
  /// Height of the compact bottom navigation bar row.
  static const double navigationBarHeight = 64;

  /// Height of one destination inside the compact bottom navigation bar.
  static const double navigationBarItemHeight = 48;

  /// Width of the wide-layout navigation rail.
  static const double navigationRailWidth = 80;

  /// Height of one destination inside the wide-layout navigation rail.
  static const double navigationRailItemHeight = 56;

  /// Maximum content width on wide layouts for comfortable reading.
  static const double maxContentWidth = 960;

  /// Maximum width of a page that shows two panes side by side.
  static const double maxTwoPaneWidth = 1280;

  /// Width of the list beside a detail pane.
  static const double listPaneWidth = 408;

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
  static const double iconXl = 32;

  /// Minimum touch target for icon-only actions.
  static const double minTapTarget = 48;
}

abstract final class AppTextSizes {
  static const double caption = 11;
  static const double body = 14;
  static const double appBarTitle = 22;
}
