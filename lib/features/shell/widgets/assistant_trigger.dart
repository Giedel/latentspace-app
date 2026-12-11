import 'package:material_ui/material_ui.dart';

/// Circular assistant action used by the bottom bar and the navigation rail.
class AssistantTrigger extends StatelessWidget {
  const AssistantTrigger({
    super.key,
    required this.onTap,
    this.size = 52,
  });

  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Semantics(
      button: true,
      label: 'Open assistant',
      child: Material(
        color: colorScheme.primary,
        shape: const CircleBorder(),
        elevation: 4,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(
              Icons.auto_awesome,
              color: colorScheme.onPrimary,
              size: size * 0.5,
            ),
          ),
        ),
      ),
    );
  }
}
