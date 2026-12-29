import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../models/shell_destination.dart';
import 'assistant_trigger.dart';
import 'navigation_destination_button.dart';

/// Wide-layout navigation rail with the assistant action at the top.
///
/// Destinations are icon-only for a minimal look; accessible labels are kept
/// through semantics and tooltips. Each destination owns its full width, so the
/// selected indicator spans the entire destination instead of a small pill
/// around the icon.
class AppNavigationRail extends StatelessWidget {
  const AppNavigationRail({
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
    return SizedBox(
      width: AppSizes.navigationRailWidth,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.only(
              top: AppSpacing.md,
              bottom: AppSpacing.lg,
            ),
            child: AssistantTrigger(onTap: onAssistant, onHold: onConversation),
          ),
          for (final destination in ShellDestination.values)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xs,
                vertical: AppSpacing.xxs,
              ),
              child: SizedBox(
                height: AppSizes.navigationRailItemHeight,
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
          const Spacer(),
        ],
      ),
    );
  }
}
