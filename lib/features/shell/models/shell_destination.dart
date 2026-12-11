import 'package:hugeicons/hugeicons.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/constants/app_strings.dart';

/// The four primary navigation destinations reachable from the application shell.
///
/// The Assistant is a global overlay triggered from the navigation, not a
/// destination. Icons come from the stroke-rounded Hugeicons set.
enum ShellDestination {
  home(
    label: AppStrings.navHome,
    appBarTitle: AppConstants.appTitle,
    icon: HugeIcons.strokeRoundedHome01,
  ),
  planner(
    label: AppStrings.navPlanner,
    appBarTitle: AppStrings.navPlanner,
    icon: HugeIcons.strokeRoundedCalendar01,
  ),
  library(
    label: AppStrings.navLibrary,
    appBarTitle: AppStrings.navLibrary,
    icon: HugeIcons.strokeRoundedFolder01,
  ),
  finances(
    label: AppStrings.navFinances,
    appBarTitle: AppStrings.navFinances,
    icon: HugeIcons.strokeRoundedWallet01,
  );

  const ShellDestination({
    required this.label,
    required this.appBarTitle,
    required this.icon,
  });

  final String label;
  final String appBarTitle;

  /// Hugeicons JSON icon data for the stroke-rounded style.
  final List<List<dynamic>> icon;

  /// Index within the shell [IndexedStack].
  int get embeddedIndex => switch (this) {
    ShellDestination.home => 0,
    ShellDestination.planner => 1,
    ShellDestination.library => 2,
    ShellDestination.finances => 3,
  };
}
