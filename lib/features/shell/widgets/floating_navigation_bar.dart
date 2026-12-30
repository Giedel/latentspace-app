import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../models/shell_destination.dart';
import 'assistant_trigger.dart';
import 'navigation_destination_button.dart';

/// See-through, floating pill-shaped bottom navigation bar.
///
/// Page content scrolls behind it, blurred so the icons stay readable. While
/// [visible] is false the bar rests below the screen edge.
///
/// Shows the four primary destinations as icon-only actions with the
/// assistant action in the center. Only used on compact layouts; wide layouts
/// use a navigation rail. Each destination owns its full segment, so the
/// selected background spans the whole item width.
class FloatingNavigationBar extends StatelessWidget {
  const FloatingNavigationBar({
    super.key,
    required this.current,
    required this.onSelected,
    required this.onAssistant,
    this.visible = true,
    this.onFocused,
  });

  final ShellDestination current;
  final ValueChanged<ShellDestination> onSelected;
  final VoidCallback onAssistant;
  final bool visible;

  /// Called when keyboard focus reaches the bar, also while it is hidden.
  final VoidCallback? onFocused;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final borderRadius = BorderRadius.circular(AppRadius.pill);
    final opacity = MediaQuery.highContrastOf(context)
        ? 1.0
        : theme.brightness == Brightness.dark
        ? AppGlass.darkOpacity
        : AppGlass.lightOpacity;

    final bar = SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.xs,
          AppSpacing.lg,
          AppSpacing.md,
        ),
        child: Container(
          key: const ValueKey('navigation-bar'),
          height: AppSizes.navigationBarHeight + 8,
          decoration: BoxDecoration(
            borderRadius: borderRadius,
            // Drawn only outside the pill; it would darken the glass.
            boxShadow: [
              for (final shadow in AppElevation.floating)
                shadow.copyWith(blurStyle: BlurStyle.outer),
            ],
          ),
          child: ClipRRect(
            borderRadius: borderRadius,
            child: Stack(
              children: [
                Positioned.fill(
                  child: BackdropFilter(
                    filter: ImageFilter.blur(
                      sigmaX: AppGlass.blur,
                      sigmaY: AppGlass.blur,
                    ),
                    child: ColoredBox(
                      key: const ValueKey('navigation-bar-glass'),
                      color: colorScheme.surfaceContainerLowest.withValues(
                        alpha: opacity,
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: Padding(
                    // Keeps the active pill clear of the bar's rounded ends
                    // without shrinking any individual destination.
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                    ),
                    child: Row(
                      children: [
                        for (final destination in ShellDestination.values) ...[
                          Expanded(
                            child: SizedBox(
                              height: AppSizes.navigationBarItemHeight,
                              child: NavigationDestinationButton(
                                key: ValueKey('nav-${destination.name}'),
                                destination: destination,
                                selected: current == destination,
                                onTap: () {
                                  if (current == destination) return;
                                  onSelected(destination);
                                },
                              ),
                            ),
                          ),
                          if (destination == ShellDestination.calendar)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.sm,
                              ),
                              child: AssistantTrigger(onTap: onAssistant),
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
                // Painted above the items so the outline stays crisp if a pill
                // ever reaches the bar's edge.
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: borderRadius,
                        border: Border.all(
                          color: colorScheme.outlineVariant.withValues(
                            alpha: 0.3,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) {
        if (focused) onFocused?.call();
      },
      child: IgnorePointer(
        ignoring: !visible,
        child: AnimatedSlide(
          key: const ValueKey('navigation-bar-slide'),
          offset: visible ? Offset.zero : const Offset(0, 1.2),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : AppMotion.base,
          curve: visible ? AppMotion.entrance : AppMotion.exit,
          child: bar,
        ),
      ),
    );
  }
}
