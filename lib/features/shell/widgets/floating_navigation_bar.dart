import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../models/shell_destination.dart';
import 'assistant_trigger.dart';

/// Sleek, floating pill-shaped bottom navigation bar.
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
    final colorScheme = Theme.of(context).colorScheme;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.sm,
          AppSpacing.lg,
          AppSpacing.md,
        ),
        child: Container(
          height: AppSizes.navigationBarHeight + 8,
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHigh.withValues(alpha: 0.96),
            borderRadius: BorderRadius.circular(AppRadius.pill),
            border: Border.all(
              color: colorScheme.outlineVariant.withValues(alpha: 0.35),
            ),
            boxShadow: AppElevation.floating,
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
    final colorScheme = Theme.of(context).colorScheme;
    final color = selected ? colorScheme.primary : colorScheme.onSurfaceVariant;

    return Semantics(
      button: true,
      selected: selected,
      label: destination.label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xs,
            vertical: AppSpacing.sm,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: AppMotion.base,
                curve: AppMotion.standard,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.xxs,
                ),
                decoration: BoxDecoration(
                  color: selected
                      ? colorScheme.primary.withValues(alpha: 0.12)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                ),
                child: Icon(
                  selected ? destination.selectedIcon : destination.icon,
                  color: color,
                  size: AppSizes.iconMd,
                ),
              ),
              const SizedBox(height: AppSpacing.xxs),
              AnimatedDefaultTextStyle(
                duration: AppMotion.base,
                curve: AppMotion.standard,
                style: TextStyle(
                  color: color,
                  fontSize: AppTextSizes.caption,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
                child: Text(
                  destination.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
