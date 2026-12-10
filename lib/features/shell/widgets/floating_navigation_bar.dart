import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_tokens.dart';
import '../models/shell_destination.dart';

/// Sleek, pill-shaped floating bottom navigation bar.
class FloatingNavigationBar extends ConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final pillColor = isLight ? const Color(0xFF1E293B) : const Color(0xFF0F172A);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        child: Container(
          height: 64,
          decoration: BoxDecoration(
            color: pillColor,
            borderRadius: BorderRadius.circular(32),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.15),
                blurRadius: 16,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _NavBarItem(
                destination: ShellDestination.home,
                selected: current == ShellDestination.home,
                onTap: () => onSelected(ShellDestination.home),
              ),
              _NavBarItem(
                destination: ShellDestination.planner,
                selected: current == ShellDestination.planner,
                onTap: () => onSelected(ShellDestination.planner),
              ),
              // Center gap for Assistant Trigger
              const SizedBox(width: 48),
              _NavBarItem(
                destination: ShellDestination.library,
                selected: current == ShellDestination.library,
                onTap: () => onSelected(ShellDestination.library),
              ),
              _NavBarItem(
                destination: ShellDestination.finances,
                selected: current == ShellDestination.finances,
                onTap: () => onSelected(ShellDestination.finances),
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
    final selectedColor = Colors.white;
    final unselectedColor = Colors.white54;
    final color = selected ? selectedColor : unselectedColor;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
