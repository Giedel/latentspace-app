import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../models/shell_destination.dart';

/// Compact bottom navigation bar with a notch for the center assistant action.
///
/// Home, History, and Settings are shown here. Assistant is the docked center
/// action provided by the shell, matching the approved navigation design.
class AppNavigationBar extends StatelessWidget {
  const AppNavigationBar({
    super.key,
    required this.current,
    required this.onSelected,
  });

  final ShellDestination current;
  final ValueChanged<ShellDestination> onSelected;

  @override
  Widget build(BuildContext context) {
    return BottomAppBar(
      shape: const CircularNotchedRectangle(),
      notchMargin: AppSpacing.sm,
      padding: EdgeInsets.zero,
      child: SizedBox(
        height: AppSizes.navigationBarHeight,
        child: Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Expanded(
                    child: _NavBarItem(
                      destination: ShellDestination.home,
                      selected: current == ShellDestination.home,
                      onTap: () => onSelected(ShellDestination.home),
                    ),
                  ),
                  Expanded(
                    child: _NavBarItem(
                      destination: ShellDestination.history,
                      selected: false,
                      onTap: () => onSelected(ShellDestination.history),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSizes.assistantActionGap),
            Expanded(
              child: Row(
                children: [
                  Expanded(
                    child: _NavBarItem(
                      destination: ShellDestination.settings,
                      selected: current == ShellDestination.settings,
                      onTap: () => onSelected(ShellDestination.settings),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavBarItem extends StatelessWidget {
  const _NavBarItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final ShellDestination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final color = selected ? colorScheme.primary : colorScheme.onSurfaceVariant;

    return InkWell(
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            selected ? destination.selectedIcon : destination.icon,
            color: color,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            destination.label,
            style: TextStyle(
              color: color,
              fontSize: AppTextSizes.caption,
              fontWeight: selected ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ],
      ),
    );
  }
}
