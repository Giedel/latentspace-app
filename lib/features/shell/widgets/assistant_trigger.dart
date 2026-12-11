import 'package:hugeicons/hugeicons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';

/// Circular assistant action used by the bottom bar and the navigation rail.
class AssistantTrigger extends StatelessWidget {
  const AssistantTrigger({super.key, required this.onTap, this.size = 52});

  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Tooltip(
      message: 'Assistant',
      child: Semantics(
        button: true,
        label: 'Open assistant',
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: AppElevation.soft,
          ),
          child: Material(
            color: colorScheme.primary,
            shape: const CircleBorder(),
            child: InkWell(
              onTap: onTap,
              customBorder: const CircleBorder(),
              child: SizedBox(
                width: size,
                height: size,
                child: HugeIcon(
                  icon: HugeIcons.strokeRoundedSparkles,
                  color: colorScheme.onPrimary,
                  size: size * 0.5,
                  strokeWidth: 1.8,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
