import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_tokens.dart';

/// A gentle entrance animation for page content.
///
/// Content fades and rises a few pixels when first built. The animation is
/// short, runs once, and never blocks interaction, so it adds polish without
/// making the interface feel slower.
class AppReveal extends StatelessWidget {
  const AppReveal({
    super.key,
    required this.child,
    this.offset = 12,
    this.duration = AppMotion.slow,
    this.curve = AppMotion.entrance,
  });

  final Widget child;
  final double offset;
  final Duration duration;
  final Curve curve;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: duration,
      curve: curve,
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, offset * (1 - value)),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}
