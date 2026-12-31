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
/// borders. When [onTap] is provided it behaves like a button: it lifts subtly
/// under a mouse pointer, shows a keyboard focus ring, and compresses gently
/// while pressed. Non-interactive surfaces never show hover or press states.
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
    this.selected = false,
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

  /// Marks the item whose detail is open beside the list.
  final bool selected;
  final bool elevated;
  final Gradient? gradient;

  @override
  State<AppSurface> createState() => _AppSurfaceState();
}

class _AppSurfaceState extends State<AppSurface> {
  bool _pressed = false;
  bool _hovered = false;
  bool _focused = false;

  bool get _interactive => widget.onTap != null;

  Color _background(ColorScheme colors) {
    return switch (widget.tone) {
      AppSurfaceTone.plain => colors.surfaceContainerLowest,
      AppSurfaceTone.tonal => colors.surfaceContainerLow,
      AppSurfaceTone.raised => colors.surfaceContainer,
      AppSurfaceTone.accent => colors.primaryContainer,
    };
  }

  /// A barely-there primary tint communicates hover without changing the
  /// surface's identity.
  Color? _surfaceColor(ColorScheme colors) {
    if (widget.gradient != null) return null;
    final base = widget.selected
        ? Color.alphaBlend(
            colors.primary.withValues(alpha: 0.09),
            _background(colors),
          )
        : _background(colors);
    if (!_interactive || !_hovered) return base;
    return Color.alphaBlend(colors.primary.withValues(alpha: 0.035), base);
  }

  Border? _border(ColorScheme colors) {
    if (!widget.border && !_interactive) return null;
    if (_focused) {
      return Border.all(
        color: colors.primary.withValues(alpha: 0.55),
        width: 1.5,
      );
    }
    if (widget.selected) {
      return Border.all(color: colors.primary.withValues(alpha: 0.4));
    }
    if (!widget.border) return null;
    return Border.all(
      color: colors.outlineVariant.withValues(alpha: _hovered ? 0.7 : 0.45),
    );
  }

  List<BoxShadow>? _shadow(Brightness brightness) {
    if (brightness == Brightness.dark) return null;
    final lifted = _interactive && (_hovered || _focused);
    if (lifted) return AppElevation.hover;
    if (widget.elevated) return AppElevation.soft;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final borderRadius = BorderRadius.circular(widget.radius);
    final animationsDisabled = MediaQuery.disableAnimationsOf(context);
    final duration = animationsDisabled ? Duration.zero : AppMotion.fast;

    final content = Padding(padding: widget.padding, child: widget.child);

    final decorated = AnimatedContainer(
      duration: duration,
      curve: AppMotion.standard,
      margin: widget.margin,
      decoration: BoxDecoration(
        color: _surfaceColor(colors),
        gradient: widget.gradient,
        borderRadius: borderRadius,
        border: _border(colors),
        boxShadow: _shadow(theme.brightness),
      ),
      clipBehavior: Clip.antiAlias,
      child: _interactive
          ? Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: widget.onTap,
                borderRadius: borderRadius,
                hoverColor: Colors.transparent,
                focusColor: Colors.transparent,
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
        duration: duration,
        curve: AppMotion.standard,
        child: decorated,
      ),
    );
  }
}
