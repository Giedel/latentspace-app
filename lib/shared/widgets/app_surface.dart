import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_tokens.dart';

/// Visual weight of an [AppSurface].
enum AppSurfaceTone {
  /// Quiet canvas-level surface; reads as part of the page.
  plain,

  /// Light tonal layer used for most grouped content.
  tonal,

  /// Slightly stronger layer for interactive rows and nested cards.
  raised,

  /// Lavender accent surface for highlighted, assistant-led content.
  accent,
}

/// The core surface primitive of the LatentSpace design system.
///
/// A soft, generously rounded container with tonal layering instead of heavy
/// borders. When [onTap] is provided it behaves like a button and gently
/// compresses while pressed, giving touch interaction a tactile feel without
/// adding visual controls.
class AppSurface extends StatefulWidget {
  const AppSurface({
    super.key,
    required this.child,
    this.tone = AppSurfaceTone.tonal,
    this.padding = const EdgeInsets.all(AppSpacing.lg),
    this.margin,
    this.radius = AppRadius.xl,
    this.onTap,
    this.semanticLabel,
    this.border = false,
    this.elevated = false,
    this.gradient,
  });

  final Widget child;
  final AppSurfaceTone tone;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double radius;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final bool border;
  final bool elevated;
  final Gradient? gradient;

  @override
  State<AppSurface> createState() => _AppSurfaceState();
}

class _AppSurfaceState extends State<AppSurface> {
  bool _pressed = false;

  bool get _interactive => widget.onTap != null;

  Color _background(ColorScheme colors) {
    return switch (widget.tone) {
      AppSurfaceTone.plain => colors.surfaceContainerLowest,
      AppSurfaceTone.tonal => colors.surfaceContainerLow,
      AppSurfaceTone.raised => colors.surfaceContainer,
      AppSurfaceTone.accent => colors.primaryContainer,
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final borderRadius = BorderRadius.circular(widget.radius);

    final content = Padding(padding: widget.padding, child: widget.child);

    final decorated = Container(
      margin: widget.margin,
      decoration: BoxDecoration(
        color: widget.gradient == null ? _background(colors) : null,
        gradient: widget.gradient,
        borderRadius: borderRadius,
        border: widget.border
            ? Border.all(color: colors.outlineVariant.withValues(alpha: 0.45))
            : null,
        boxShadow: widget.elevated ? AppElevation.soft : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: _interactive
          ? Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: widget.onTap,
                borderRadius: borderRadius,
                onHighlightChanged: (pressed) {
                  if (_pressed == pressed) return;
                  setState(() => _pressed = pressed);
                },
                child: content,
              ),
            )
          : content,
    );

    if (!_interactive) return decorated;

    return Semantics(
      button: true,
      label: widget.semanticLabel,
      child: AnimatedScale(
        scale: _pressed ? 0.985 : 1,
        duration: AppMotion.fast,
        curve: AppMotion.standard,
        child: decorated,
      ),
    );
  }
}
