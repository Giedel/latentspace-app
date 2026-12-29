import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../models/shell_destination.dart';
import 'assistant_trigger.dart';
import 'navigation_destination_button.dart';

/// Sleek, floating pill-shaped bottom navigation bar.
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
    required this.onConversation,
  });

  final ShellDestination current;
  final ValueChanged<ShellDestination> onSelected;
  final VoidCallback onAssistant;
  final VoidCallback onConversation;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final borderRadius = BorderRadius.circular(AppRadius.pill);

    return SafeArea(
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
            color: colorScheme.surfaceContainerLowest.withValues(alpha: 0.92),
            borderRadius: borderRadius,
            boxShadow: AppElevation.floating,
          ),
          child: ClipRRect(
            borderRadius: borderRadius,
            child: Stack(
              children: [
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
                          if (destination == ShellDestination.planner)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.sm,
                              ),
                              child: AssistantTrigger(
                                onTap: onAssistant,
                                onHold: onConversation,
                              ),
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
  }
}
