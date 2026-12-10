import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/constants/app_strings.dart';

/// The four primary navigation destinations reachable from the application shell.
///
/// Assistant is presented as the center floating action in the navigation bar,
/// while History, Planner, Library, and Finances are reachable as embedded tabs
/// or full-screen pages.
enum ShellDestination {
  home(
    label: AppStrings.navHome,
    appBarTitle: AppConstants.appTitle,
    icon: Icons.home_outlined,
    selectedIcon: Icons.home,
  ),
  planner(
    label: AppStrings.navPlanner,
    appBarTitle: AppStrings.navPlanner,
    icon: Icons.calendar_today_outlined,
    selectedIcon: Icons.calendar_today,
  ),
  library(
    label: AppStrings.navLibrary,
    appBarTitle: AppStrings.navLibrary,
    icon: Icons.folder_outlined,
    selectedIcon: Icons.folder,
  ),
  finances(
    label: AppStrings.navFinances,
    appBarTitle: AppStrings.navFinances,
    icon: Icons.account_balance_outlined,
    selectedIcon: Icons.account_balance,
  ),
  history(
    label: AppStrings.navHistory,
    appBarTitle: AppStrings.navHistory,
    icon: Icons.history_outlined,
    selectedIcon: Icons.history,
  ),
  assistant(
    label: AppStrings.navAssistant,
    appBarTitle: AppStrings.navAssistant,
    icon: Icons.auto_awesome_outlined,
    selectedIcon: Icons.auto_awesome,
  ),
  settings(
    label: AppStrings.navSettings,
    appBarTitle: AppStrings.navSettings,
    icon: Icons.settings_outlined,
    selectedIcon: Icons.settings,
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

  /// Whether this destination is an embedded tab in the shell [IndexedStack].
  bool get isEmbeddedTab => this == home || this == planner || this == library || this == finances;

  /// Index within the shell [IndexedStack]. Only valid for [isEmbeddedTab].
  int get embeddedIndex => switch (this) {
        ShellDestination.home => 0,
        ShellDestination.planner => 1,
        ShellDestination.library => 2,
        ShellDestination.finances => 3,
        _ => 0,
      };
}
