import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../models/shell_destination.dart';
import 'assistant_trigger.dart';

/// Sleek, floating pill-shaped bottom navigation bar.
///
/// Shows the four primary destinations as icon-only actions with the
/// assistant action in the center. Only used on compact layouts; wide layouts
/// use a navigation rail.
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
    final colorScheme = Theme.of(context).colorScheme;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.xs,
          AppSpacing.lg,
          AppSpacing.md,
        ),
        child: Container(
          height: AppSizes.navigationBarHeight + 8,
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerLowest.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(AppRadius.pill),
            border: Border.all(
              color: colorScheme.outlineVariant.withValues(alpha: 0.3),
            ),
            boxShadow: AppElevation.floating,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            child: Row(
              children: [
                for (final destination in ShellDestination.values) ...[
                  Expanded(
                    child: _NavBarItem(
                      key: ValueKey('nav-${destination.name}'),
                      destination: destination,
                      selected: current == destination,
                      onTap: () {
                        if (current == destination) return;
                        HapticFeedback.selectionClick();
                        onSelected(destination);
                      },
                    ),
                  ),
                  if (destination == ShellDestination.planner)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.xs,
                      ),
                      child: AssistantTrigger(onTap: onAssistant),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavBarItem extends StatelessWidget {
  const _NavBarItem({
    super.key,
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

    return Semantics(
      button: true,
      selected: selected,
      label: destination.label,
      child: Tooltip(
        message: destination.label,
        child: InkWell(
          onTap: onTap,
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          child: Center(
            child: AnimatedContainer(
              duration: AppMotion.base,
              curve: AppMotion.standard,
              width: selected ? 46 : 42,
              height: 42,
              decoration: BoxDecoration(
                color: selected
                    ? colorScheme.primary.withValues(alpha: 0.12)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(AppRadius.pill),
              ),
              child: Center(
                child: AnimatedScale(
                  scale: selected ? 1 : 0.94,
                  duration: AppMotion.base,
                  curve: AppMotion.standard,
                  child: Icon(destination.icon, color: color, size: 24),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
