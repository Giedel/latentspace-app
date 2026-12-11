import 'package:hugeicons/hugeicons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../models/shell_destination.dart';
import 'assistant_trigger.dart';

/// Wide-layout navigation rail with the assistant action at the top.
///
/// Destinations are icon-only for a minimal look; accessible labels are kept
/// on the icons.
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

  int get _selectedIndex => switch (current) {
    ShellDestination.home => 0,
    ShellDestination.planner => 1,
    ShellDestination.library => 2,
    ShellDestination.finances => 3,
  };

  @override
  Widget build(BuildContext context) {
    return NavigationRail(
      selectedIndex: _selectedIndex,
      onDestinationSelected: (index) =>
          onSelected(ShellDestination.values[index]),
      labelType: NavigationRailLabelType.none,
      groupAlignment: -0.85,
      leading: Padding(
        padding: const EdgeInsets.only(
          top: AppSpacing.sm,
          bottom: AppSpacing.xl,
        ),
        child: AssistantTrigger(onTap: onAssistant),
      ),
      destinations: [
        for (final destination in ShellDestination.values)
          NavigationRailDestination(
            icon: HugeIcon(icon: destination.icon, size: 24),
            label: Text(destination.label),
          ),
      ],
    );
  }
}
