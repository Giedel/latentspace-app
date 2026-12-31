// The editor package still looks up this older Material library.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as legacy;
import 'package:flutter_quill/flutter_quill.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_category_colors.dart';
import '../../../core/theme/app_tokens.dart';

/// The text of a note, with its formatting, inside a scrolling page.
class NoteTextEditor extends StatelessWidget {
  const NoteTextEditor({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.scrollController,
  });

  final QuillController controller;
  final FocusNode focusNode;

  /// The one of the page around it, so the cursor stays in view.
  final ScrollController scrollController;

  static const double _minHeight = 240;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Note text',
      child: _EditorScope(
        child: Builder(
          builder: (scope) => QuillEditor(
            controller: controller,
            focusNode: focusNode,
            scrollController: scrollController,
            config: QuillEditorConfig(
              scrollable: false,
              minHeight: _minHeight,
              placeholder: 'Start writing…',
              customStyles: _styles(context),
              customStyleBuilder: (attribute) =>
                  attribute.key == Attribute.background.key
                  ? TextStyle(
                      backgroundColor: AppCategoryColors.of(context).amber
                          .withValues(alpha: 0.3),
                    )
                  : const TextStyle(),
              embedBuilders: const [_DividerBuilder()],
              unknownEmbedBuilder: const _UnknownBuilder(),
              textSelectionControls: materialTextSelectionControls,
              // A tap in the menu is still inside the text field.
              contextMenuBuilder: (_, state) => TextFieldTapRegion(
                child: AdaptiveTextSelectionToolbar.buttonItems(
                  buttonItems: state.contextMenuButtonItems,
                  anchors: state.contextMenuAnchors,
                ),
              ),
              // Notes have no links, and none may open by accident.
              onLaunchUrl: (_) {},
              linkActionPickerDelegate: (_, _, _) async => LinkMenuAction.none,
            ),
          ),
        ),
      ),
    );
  }

  static DefaultStyles _styles(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final body = theme.textTheme.bodyLarge!.copyWith(height: 1.5);
    const none = HorizontalSpacing.zero;
    DefaultTextBlockStyle block(
      TextStyle style, [
      double above = 0,
      BoxDecoration? decoration,
    ]) => DefaultTextBlockStyle(
      style,
      none,
      VerticalSpacing(above, 0),
      VerticalSpacing.zero,
      decoration,
    );
    return DefaultStyles(
      paragraph: block(body),
      placeHolder: block(body.copyWith(color: colors.onSurfaceVariant)),
      bold: const TextStyle(fontWeight: FontWeight.w700),
      italic: const TextStyle(fontStyle: FontStyle.italic),
      underline: const TextStyle(decoration: TextDecoration.underline),
      strikeThrough: const TextStyle(decoration: TextDecoration.lineThrough),
      h1: block(theme.textTheme.headlineSmall!, AppSpacing.lg),
      h2: block(theme.textTheme.titleLarge!, AppSpacing.md),
      h3: block(theme.textTheme.titleMedium!, AppSpacing.sm),
      sizeSmall: theme.textTheme.bodySmall,
      quote: block(
        body.copyWith(color: colors.onSurfaceVariant),
        AppSpacing.xs,
        BoxDecoration(
          border: Border(
            left: BorderSide(color: colors.primary, width: AppSpacing.xs),
          ),
        ),
      ),
      leading: block(body),
      lists: DefaultListBlockStyle(
        body,
        none,
        const VerticalSpacing(AppSpacing.xs, 0),
        VerticalSpacing.zero,
        null,
        _CheckboxBuilder(),
      ),
    );
  }
}

/// What the editor package looks up above itself: a theme and texts of
/// Flutter's own Material library, in the colours of this app.
class _EditorScope extends StatelessWidget {
  const _EditorScope({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Localizations.override(
      context: context,
      locale: const Locale('en'),
      delegates: const [
        FlutterQuillLocalizations.delegate,
        legacy.DefaultMaterialLocalizations.delegate,
      ],
      child: legacy.Theme(
        data: legacy.ThemeData(
          platform: theme.platform,
          colorScheme:
              legacy.ColorScheme.fromSeed(
                seedColor: colors.primary,
                brightness: theme.brightness,
              ).copyWith(
                primary: colors.primary,
                onPrimary: colors.onPrimary,
                surface: colors.surface,
                onSurface: colors.onSurface,
              ),
        ),
        child: DefaultTextStyle.merge(
          style: theme.textTheme.bodyLarge,
          child: child,
        ),
      ),
    );
  }
}

class _CheckboxBuilder extends QuillCheckboxBuilder {
  @override
  Widget build({
    required BuildContext context,
    required bool isChecked,
    required ValueChanged<bool> onChanged,
  }) => _NoteCheckbox(isChecked: isChecked, onChanged: onChanged);
}

class _NoteCheckbox extends StatelessWidget {
  const _NoteCheckbox({required this.isChecked, required this.onChanged});

  final bool isChecked;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      checked: isChecked,
      label: 'Done',
      onTap: () => onChanged(!isChecked),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: () => onChanged(!isChecked),
        child: Icon(
          isChecked
              ? Symbols.check_box_rounded
              : Symbols.check_box_outline_blank_rounded,
          size: AppSizes.iconMd,
          color: isChecked ? colors.primary : colors.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _DividerBuilder extends EmbedBuilder {
  const _DividerBuilder();

  @override
  String get key => 'divider';

  @override
  Widget build(BuildContext context, EmbedContext embedContext) =>
      const Divider(height: AppSpacing.xl);
}

/// Something this app cannot show, such as a pasted picture.
class _UnknownBuilder extends EmbedBuilder {
  const _UnknownBuilder();

  @override
  String get key => 'unknown';

  @override
  Widget build(BuildContext context, EmbedContext embedContext) =>
      const SizedBox.shrink();
}
