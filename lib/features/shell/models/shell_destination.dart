import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/constants/app_strings.dart';

/// The four primary navigation destinations reachable from the application shell.
///
/// This enum is the single place to customize a destination icon: replace the
/// `*_rounded` Material Symbol below. The selected state is produced from the
/// same glyph by the rounded variable font's `FILL` axis (see `AppRoundedIcon`),
/// so no second "filled" name is needed and the two states can never drift.
///
/// The Assistant is a global overlay triggered from the navigation, not a
/// destination. Icons come from the Material Symbols rounded set.
enum ShellDestination {
  home(
    label: AppStrings.navHome,
    appBarTitle: AppConstants.appTitle,
    icon: Symbols.home_rounded,
  ),
  planner(
    label: AppStrings.navPlanner,
    appBarTitle: AppStrings.navPlanner,
    icon: Symbols.calendar_month_rounded,
  ),
  library(
    label: AppStrings.navLibrary,
    appBarTitle: AppStrings.navLibrary,
    icon: Symbols.folder_rounded,
  ),
  finances(
    label: AppStrings.navFinances,
    appBarTitle: AppStrings.navFinances,
    icon: Symbols.account_balance_wallet_rounded,
  );

  const ShellDestination({
    required this.label,
    required this.appBarTitle,
    required this.icon,
  });

  final String label;
  final String appBarTitle;

  /// Outline rounded glyph; the active state fills it through the font's
  /// `FILL` axis rather than a separate icon name.
  final IconData icon;

  /// Index within the shell [IndexedStack].
  int get embeddedIndex => switch (this) {
    ShellDestination.home => 0,
    ShellDestination.planner => 1,
    ShellDestination.library => 2,
    ShellDestination.finances => 3,
  };
}
