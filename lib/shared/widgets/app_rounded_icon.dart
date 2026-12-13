import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_tokens.dart';

/// A Material Symbols Rounded glyph that can render the outline or filled
/// style of the same icon.
///
/// The bundled `MaterialSymbolsRounded` font is a variable font whose `FILL`
/// axis runs from 0 (outline) to 1 (filled). Choosing a value on that axis
/// means one `Symbols.*_rounded` code point covers both states, so a
/// navigation destination only needs a single icon definition.
///
/// The style is applied directly, with no implicit animation: navigation icons
/// switch between states immediately.
class AppRoundedIcon extends StatelessWidget {
  const AppRoundedIcon(
    this.icon, {
    super.key,
    this.size = AppSizes.iconLg,
    this.color,
    this.filled = false,
    this.semanticLabel,
  });

  final IconData icon;
  final double size;
  final Color? color;
  final bool filled;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final effectiveColor =
        color ??
        DefaultTextStyle.of(context).style.color ??
        Theme.of(context).colorScheme.onSurfaceVariant;

    final glyph = SizedBox(
      width: size,
      height: size,
      child: Center(
        child: Text(
          String.fromCharCode(icon.codePoint),
          maxLines: 1,
          softWrap: false,
          textAlign: TextAlign.center,
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            inherit: false,
            color: effectiveColor,
            fontSize: size,
            height: 1,
            fontFamily: icon.fontFamily,
            package: icon.fontPackage,
            fontVariations: [FontVariation('FILL', filled ? 1 : 0)],
          ),
        ),
      ),
    );

    return Semantics(
      label: semanticLabel,
      child: ExcludeSemantics(child: glyph),
    );
  }
}
