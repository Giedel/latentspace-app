import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../models/shell_destination.dart';

/// Wide-layout navigation rail with the assistant FAB at the top.
class AppNavigationRail extends StatelessWidget {
  const AppNavigationRail({
    super.key,
    required this.current,
    required this.onSelected,
    required this.onAssistant,
  });

  final ShellDestination current;
  final ValueChanged<ShellDestination> onSelected;
  final VoidCallback onAssistant;

  static const List<ShellDestination> _destinations = [
    ShellDestination.home,
    ShellDestination.planner,
    ShellDestination.library,
    ShellDestination.finances,
  ];

  int get _selectedIndex => switch (current) {
        ShellDestination.home => 0,
        ShellDestination.planner => 1,
        ShellDestination.library => 2,
        ShellDestination.finances => 3,
        _ => 0,
      };

  @override
  Widget build(BuildContext context) {
    return NavigationRail(
      selectedIndex: _selectedIndex,
      onDestinationSelected: (index) => onSelected(_destinations[index]),
      labelType: NavigationRailLabelType.all,
      destinations: [
        for (final destination in _destinations)
          NavigationRailDestination(
            icon: Icon(destination.icon),
            selectedIcon: Icon(destination.selectedIcon),
            label: Text(destination.label),
          ),
      ],
    );
  }
}