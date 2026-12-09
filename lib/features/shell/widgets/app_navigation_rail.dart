import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../models/shell_destination.dart';
import 'assistant_action_button.dart';

/// Wide-layout navigation rail with the assistant action at the top.
class AppNavigationRail extends StatelessWidget {
  const AppNavigationRail({
    super.key,
    required this.current,
    required this.onSelected,
    required this.onAssistant,
  });

  static const List<ShellDestination> _destinations = [
    ShellDestination.home,
    ShellDestination.history,
    ShellDestination.settings,
  ];

  final ShellDestination current;
  final ValueChanged<ShellDestination> onSelected;
  final VoidCallback onAssistant;

  int get _selectedIndex => switch (current) {
        ShellDestination.settings => 2,
        _ => 0,
      };

  @override
  Widget build(BuildContext context) {
    return NavigationRail(
      selectedIndex: _selectedIndex,
      onDestinationSelected: (index) => onSelected(_destinations[index]),
      labelType: NavigationRailLabelType.all,
      leading: Padding(
        padding: const EdgeInsets.only(top: AppSpacing.md, bottom: AppSpacing.lg),
        child: AssistantActionButton(onPressed: onAssistant),
      ),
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
