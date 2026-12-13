import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../models/shell_destination.dart';
import 'assistant_trigger.dart';

/// Wide-layout navigation rail with the assistant action at the top.
///
/// Destinations are icon-only for a minimal look; accessible labels are kept
/// on the icons. This keeps the established rail behavior while matching the
/// softer visual language of the redesigned shell.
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
      onDestinationSelected: (index) {
        final destination = ShellDestination.values[index];
        if (destination == current) return;
        HapticFeedback.selectionClick();
        onSelected(destination);
      },
      labelType: NavigationRailLabelType.none,
      groupAlignment: -0.85,
      minWidth: 80,
      leading: Padding(
        padding: const EdgeInsets.only(
          top: AppSpacing.md,
          bottom: AppSpacing.xl,
        ),
        child: AssistantTrigger(onTap: onAssistant),
      ),
      destinations: [
        for (final destination in ShellDestination.values)
          NavigationRailDestination(
            icon: Icon(destination.icon, semanticLabel: destination.label),
            label: Text(destination.label),
          ),
      ],
    );
  }
}
