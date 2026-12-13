import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_rounded_icon.dart';
import '../models/shell_destination.dart';

/// One destination inside the bottom navigation bar or the navigation rail.
///
/// The selected pill fills the whole box it is given, so the active background
/// always spans the full width of its navigation item. The icon switches
/// immediately between the outline and filled rounded styles, while the item
/// itself keeps smooth hover, press, focus, and selection feedback.
class NavigationDestinationButton extends StatefulWidget {
  const NavigationDestinationButton({
    super.key,
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final ShellDestination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<NavigationDestinationButton> createState() =>
      _NavigationDestinationButtonState();
}

class _NavigationDestinationButtonState
    extends State<NavigationDestinationButton> {
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final selected = widget.selected;
    final animationsDisabled = MediaQuery.disableAnimationsOf(context);
    final duration = animationsDisabled ? Duration.zero : AppMotion.fast;
    final borderRadius = BorderRadius.circular(AppRadius.pill);

    return Semantics(
      button: true,
      selected: selected,
      label: widget.destination.label,
      child: Tooltip(
        message: widget.destination.label,
        child: AnimatedContainer(
          duration: duration,
          curve: AppMotion.standard,
          decoration: BoxDecoration(
            color: selected
                ? colors.primary.withValues(alpha: _pressed ? 0.18 : 0.12)
                : _pressed
                ? colors.primary.withValues(alpha: 0.1)
                : _hovered
                ? colors.primary.withValues(alpha: 0.06)
                : Colors.transparent,
            borderRadius: borderRadius,
            border: _focused
                ? Border.all(
                    color: colors.primary.withValues(alpha: 0.55),
                    width: 1.4,
                  )
                : null,
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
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
              splashColor: colors.primary.withValues(alpha: 0.08),
              highlightColor: Colors.transparent,
              hoverColor: Colors.transparent,
              focusColor: Colors.transparent,
              child: Center(
                // Interaction-only scale: hover and press respond, but the
                // scale never depends on the selected state, so changing
                // destination does not resize the icon.
                child: AnimatedScale(
                  scale: _pressed ? 0.9 : (_hovered ? 1.05 : 1),
                  duration: duration,
                  curve: AppMotion.standard,
                  child: AppRoundedIcon(
                    widget.destination.icon,
                    filled: selected,
                    size: AppSizes.iconLg,
                    color: selected ? colors.primary : colors.onSurfaceVariant,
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
