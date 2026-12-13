import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../models/shell_destination.dart';
import 'assistant_trigger.dart';

/// Sleek, floating pill-shaped bottom navigation bar.
///
/// Shows the four primary destinations as icon-only actions with the
/// assistant action in the center. Only used on compact layouts; wide layouts
/// use a navigation rail. Destinations respond to pointer hover, keyboard
/// focus, and touch with visual feedback only.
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

class _NavBarItem extends StatefulWidget {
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
  State<_NavBarItem> createState() => _NavBarItemState();
}

class _NavBarItemState extends State<_NavBarItem> {
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final selected = widget.selected;
    final color = selected ? colorScheme.primary : colorScheme.onSurfaceVariant;
    final animationsDisabled = MediaQuery.disableAnimationsOf(context);
    final duration = animationsDisabled ? Duration.zero : AppMotion.fast;

    return Semantics(
      button: true,
      selected: selected,
      label: widget.destination.label,
      child: Tooltip(
        message: widget.destination.label,
        child: InkWell(
          onTap: widget.onTap,
          onHover: (hovered) {
            if (_hovered == hovered) return;
            setState(() => _hovered = hovered);
          },
          onFocusChange: (focused) {
            if (_focused == focused) return;
            setState(() => _focused = focused);
          },
          onHighlightChanged: (pressed) {
            if (_pressed == pressed) return;
            setState(() => _pressed = pressed);
          },
          borderRadius: BorderRadius.circular(AppRadius.pill),
          splashColor: colorScheme.primary.withValues(alpha: 0.08),
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          child: Center(
            child: AnimatedContainer(
              duration: duration,
              curve: AppMotion.standard,
              width: selected ? 46 : 42,
              height: 42,
              decoration: BoxDecoration(
                color: selected
                    ? colorScheme.primary.withValues(
                        alpha: _pressed ? 0.18 : 0.12,
                      )
                    : _hovered
                    ? colorScheme.primary.withValues(alpha: 0.06)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(AppRadius.pill),
                border: _focused
                    ? Border.all(
                        color: colorScheme.primary.withValues(alpha: 0.55),
                        width: 1.4,
                      )
                    : null,
              ),
              child: Center(
                child: AnimatedScale(
                  scale: _pressed
                      ? 0.88
                      : selected
                      ? 1
                      : (_hovered ? 1.06 : 0.94),
                  duration: duration,
                  curve: AppMotion.standard,
                  child: Icon(
                    widget.destination.icon,
                    color: color,
                    size: selected ? 25 : 24,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
