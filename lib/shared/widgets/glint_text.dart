import 'package:material_ui/material_ui.dart';

/// Text with a light sweeping across it while something is in progress.
///
/// It is plain text when the device asks for reduced motion.
class GlintText extends StatefulWidget {
  const GlintText(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  @override
  State<GlintText> createState() => _GlintTextState();
}

class _GlintTextState extends State<GlintText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final base = colors.onSurfaceVariant;
    final text = Text(widget.text, style: widget.style?.copyWith(color: base));
    if (MediaQuery.disableAnimationsOf(context)) return text;

    return AnimatedBuilder(
      animation: _controller,
      child: text,
      builder: (context, child) => ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: (bounds) => LinearGradient(
          colors: [
            base.withValues(alpha: 0.55),
            colors.primary,
            base.withValues(alpha: 0.55),
          ],
          stops: const [0.35, 0.5, 0.65],
          transform: _Sweep(_controller.value * 2 - 1),
        ).createShader(bounds),
        child: child,
      ),
    );
  }
}

class _Sweep extends GradientTransform {
  const _Sweep(this.offset);

  /// -1 is fully left of the text, 1 fully right.
  final double offset;

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) =>
      Matrix4.translationValues(bounds.width * offset, 0, 0);
}
