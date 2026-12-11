import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/constants/app_strings.dart';

/// The four primary navigation destinations reachable from the application shell.
///
/// The Assistant is a global overlay triggered from the navigation, not a
/// destination.
enum ShellDestination {
  home(
    label: AppStrings.navHome,
    appBarTitle: AppConstants.appTitle,
    icon: Icons.home_outlined,
    selectedIcon: Icons.home_rounded,
  ),
  planner(
    label: AppStrings.navPlanner,
    appBarTitle: AppStrings.navPlanner,
    icon: Icons.calendar_month_outlined,
    selectedIcon: Icons.calendar_month_rounded,
  ),
  library(
    label: AppStrings.navLibrary,
    appBarTitle: AppStrings.navLibrary,
    icon: Icons.folder_outlined,
    selectedIcon: Icons.folder_rounded,
  ),
  finances(
    label: AppStrings.navFinances,
    appBarTitle: AppStrings.navFinances,
    icon: Icons.account_balance_outlined,
    selectedIcon: Icons.account_balance_rounded,
  );

  const ShellDestination({
    required this.label,
    required this.appBarTitle,
    required this.icon,
    required this.selectedIcon,
  });

  final String label;
  final String appBarTitle;
  final IconData icon;
  final IconData selectedIcon;

  /// Index within the shell [IndexedStack].
  int get embeddedIndex => switch (this) {
        ShellDestination.home => 0,
        ShellDestination.planner => 1,
        ShellDestination.library => 2,
        ShellDestination.finances => 3,
      };
}
