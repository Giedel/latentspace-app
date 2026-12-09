/// Shared design tokens for spacing, radii, breakpoints, sizes, and text.
///
/// Centralizing these values keeps the new shell, dashboard, and settings
/// visually consistent and avoids scattering magic numbers across widgets.
abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

abstract final class AppRadius {
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
}

/// Responsive breakpoints expressed in logical pixels.
abstract final class AppBreakpoints {
  /// At or above this width the shell switches from a bottom bar to a rail.
  static const double medium = 600;
}

abstract final class AppSizes {
  /// Width reserved for the docked assistant action in the bottom bar.
  static const double assistantActionGap = 72;

  /// Height of the compact bottom navigation bar row.
  static const double navigationBarHeight = 64;

  /// Maximum content width on wide layouts for comfortable reading.
  static const double maxContentWidth = 900;

  /// Number of recent tasks shown on the dashboard.
  static const int recentTaskLimit = 3;

  /// Icon size for the reusable [EmptyState] illustration.
  static const double emptyStateIconSize = 40;

  /// Thickness of hairline dividers and separators.
  static const double hairline = 1;
}

abstract final class AppTextSizes {
  static const double caption = 12;
  static const double body = 14;
  static const double appBarTitle = 20;
}
