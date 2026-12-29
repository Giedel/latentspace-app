import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';

/// Circular assistant action used by the bottom bar and the navigation rail.
///
/// The gradient and soft glow make it the single, unmistakable entry point to
/// the assistant without turning it into a loud floating button. Holding it starts
/// a voice conversation.
class AssistantTrigger extends StatefulWidget {
  const AssistantTrigger({
    super.key,
    required this.onTap,
    required this.onHold,
    this.size = 52,
  });

  final VoidCallback onTap;
  final VoidCallback onHold;
  final double size;

  @override
  State<AssistantTrigger> createState() => _AssistantTriggerState();
}

class _AssistantTriggerState extends State<AssistantTrigger> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final animationsDisabled = MediaQuery.disableAnimationsOf(context);
    final duration = animationsDisabled ? Duration.zero : AppMotion.fast;

    return Tooltip(
      message: 'Assistant. Hold to talk.',
      // Holding starts a conversation, so only a pointer shows this.
      triggerMode: TooltipTriggerMode.manual,
      child: Semantics(
        button: true,
        label: 'Open assistant',
        onLongPressHint: 'start a voice conversation',
        child: AnimatedScale(
          scale: _pressed ? 0.94 : (_hovered ? 1.05 : 1),
          duration: duration,
          curve: AppMotion.standard,
          child: AnimatedContainer(
            duration: duration,
            curve: AppMotion.standard,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: colorScheme.primary.withValues(
                    alpha: _hovered ? 0.42 : 0.32,
                  ),
                  blurRadius: _hovered ? 22 : 18,
                  offset: Offset(0, _hovered ? 8 : 6),
                ),
                if (_focused)
                  BoxShadow(
                    color: colorScheme.primary.withValues(alpha: 0.5),
                    spreadRadius: 2,
                  ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: Ink(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [colorScheme.primary, colorScheme.tertiary],
                  ),
                ),
                child: InkWell(
                  onTap: widget.onTap,
                  onLongPress: widget.onHold,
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
                  hoverColor: colorScheme.onPrimary.withValues(alpha: 0.1),
                  focusColor: Colors.transparent,
                  customBorder: const CircleBorder(),
                  child: SizedBox(
                    width: widget.size,
                    height: widget.size,
                    child: Icon(
                      Symbols.auto_awesome_rounded,
                      color: colorScheme.onPrimary,
                      size: widget.size * 0.46,
                    ),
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
