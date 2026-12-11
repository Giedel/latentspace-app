import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../models/shell_destination.dart';
import 'assistant_trigger.dart';

/// Sleek, pill-shaped floating bottom navigation bar.
///
/// Shows the four primary destinations with the assistant action in the
/// center. Only used on compact layouts; wide layouts use a navigation rail.
class FloatingNavigationBar extends StatelessWidget {
  const FloatingNavigationBar({
    super.key,
    required this.current,
    required this.onSelected,
    required this.onAssistant,
  });

  final ShellDestination current;
  final ValueChanged<ShellDestination> onSelected;
  final VoidCallback onAssistant;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final pillColor = isLight ? const Color(0xFF1E293B) : const Color(0xFF0F172A);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Container(
          height: AppSizes.navigationBarHeight + 8,
          decoration: BoxDecoration(
            color: pillColor,
            borderRadius: BorderRadius.circular(36),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.15),
                blurRadius: 16,
                offset: const Offset(0, 8),
              ),
            ],
          ),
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
                  destination: ShellDestination.planner,
                  selected: current == ShellDestination.planner,
                  onTap: () => onSelected(ShellDestination.planner),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                child: AssistantTrigger(onTap: onAssistant),
              ),
              Expanded(
                child: _NavBarItem(
                  destination: ShellDestination.library,
                  selected: current == ShellDestination.library,
                  onTap: () => onSelected(ShellDestination.library),
                ),
              ),
              Expanded(
                child: _NavBarItem(
                  destination: ShellDestination.finances,
                  selected: current == ShellDestination.finances,
                  onTap: () => onSelected(ShellDestination.finances),
                ),
              ),
            ],
          ),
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
    final color = selected ? Colors.white : Colors.white54;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              selected ? destination.selectedIcon : destination.icon,
              color: color,
              size: 22,
            ),
            const SizedBox(height: 2),
            Text(
              destination.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: 10,
                fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
