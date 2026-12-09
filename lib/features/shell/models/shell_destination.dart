import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/constants/app_strings.dart';

/// The four top-level destinations reachable from the application shell.
///
/// Assistant is presented as the center action rather than a bar item, while
/// History opens its existing full-screen page. Home and Settings are the
/// embedded tabs preserved by the shell's [IndexedStack].
enum ShellDestination {
  home(
    label: AppStrings.navHome,
    appBarTitle: AppConstants.appTitle,
    icon: Icons.home_outlined,
    selectedIcon: Icons.home,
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
  bool get isEmbeddedTab => this == home || this == settings;

  /// Index within the shell [IndexedStack]. Only valid for [isEmbeddedTab].
  int get embeddedIndex => switch (this) {
        ShellDestination.home => 0,
        ShellDestination.settings => 1,
        _ => 0,
      };
}
