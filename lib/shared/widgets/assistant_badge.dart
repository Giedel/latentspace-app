import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// The assistant's mark: a sparkle on the app's gradient.
class AssistantBadge extends StatelessWidget {
  const AssistantBadge({
    super.key,
    required this.size,
    required this.iconSize,
    required this.borderRadius,
    this.boxShadow,
  });

  final double size;
  final double iconSize;
  final BorderRadius borderRadius;
  final List<BoxShadow>? boxShadow;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colors.primary, colors.tertiary],
        ),
        borderRadius: borderRadius,
        boxShadow: boxShadow,
      ),
      child: Icon(
        Symbols.auto_awesome_rounded,
        size: iconSize,
        color: colors.onPrimary,
      ),
    );
  }
}
