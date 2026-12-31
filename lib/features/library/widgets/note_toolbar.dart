import 'package:flutter_quill/flutter_quill.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/notes/note_document.dart' show NoteStyle;
import '../../../core/theme/app_tokens.dart';
import '../utils/note_editing.dart';

/// The formatting buttons of the note editor, in one row that scrolls.
class NoteToolbar extends StatelessWidget {
  const NoteToolbar({
    super.key,
    required this.controller,
    required this.isEnabled,
    required this.onCreateTodo,
    this.editorFocusNode,
  });

  final QuillController controller;
  final bool isEnabled;

  /// Keeps the keyboard open on the note body after tapping a toolbar button.
  final FocusNode? editorFocusNode;

  /// Makes a to-do of the checklist item with the cursor.
  final ValueChanged<String> onCreateTodo;

  static const _inline = [
    (NoteStyle.bold, 'Bold', Symbols.format_bold_rounded),
    (NoteStyle.italic, 'Italic', Symbols.format_italic_rounded),
    (NoteStyle.underline, 'Underline', Symbols.format_underlined_rounded),
    (NoteStyle.strike, 'Strikethrough', Symbols.strikethrough_s_rounded),
    (NoteStyle.highlight, 'Highlight', Symbols.format_ink_highlighter_rounded),
  ];

  static final _blocks = <(Attribute<Object?>, String, String, IconData)>[
    (Attribute.unchecked, 'checklist', 'Checklist', Symbols.checklist_rounded),
    (
      Attribute.ul,
      'bullets',
      'Bulleted list',
      Symbols.format_list_bulleted_rounded,
    ),
    (
      Attribute.ol,
      'numbers',
      'Numbered list',
      Symbols.format_list_numbered_rounded,
    ),
    (Attribute.blockQuote, 'quote', 'Quote', Symbols.format_quote_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    // A tap on a button must not close the keyboard.
    return TextFieldTapRegion(
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) => SingleChildScrollView(
            key: const ValueKey('note-toolbar'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: AppSpacing.xs,
            ),
            child: Row(children: _buttons(context)),
          ),
        ),
      ),
    );
  }

  List<Widget> _buttons(BuildContext context) {
    final item = isEnabled ? controller.openChecklistItem : null;
    return [
      _button(
        'undo',
        'Undo',
        Symbols.undo_rounded,
        controller.hasUndo ? controller.undo : null,
      ),
      _button(
        'redo',
        'Redo',
        Symbols.redo_rounded,
        controller.hasRedo ? controller.redo : null,
      ),
      _styleMenu(context),
      for (final (style, label, icon) in _inline)
        _toggle(style.name, label, icon, NoteEditing.attributeOf(style)),
      for (final (attribute, name, label, icon) in _blocks)
        _toggle(name, label, icon, attribute),
      _button(
        'divider',
        'Divider',
        Symbols.horizontal_rule_rounded,
        controller.insertDivider,
      ),
      _button(
        'todo',
        'Make a to-do from this item',
        Symbols.add_task_rounded,
        item == null ? null : () => onCreateTodo(item),
      ),
    ];
  }

  void _runAndKeepFocus(VoidCallback action) {
    final focus = editorFocusNode;
    if (focus != null && !focus.hasFocus) {
      focus.requestFocus();
    }
    action();
    if (focus != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!focus.hasFocus && focus.canRequestFocus) {
          focus.requestFocus();
        }
      });
    }
  }

  Widget _button(
    String name,
    String label,
    IconData icon,
    VoidCallback? onPressed, {
    bool? isSelected,
  }) => Semantics(
    toggled: isSelected,
    child: IconButton(
      key: ValueKey('note-format-$name'),
      tooltip: label,
      isSelected: isSelected,
      style: isSelected ?? false
          ? null
          : IconButton.styleFrom(backgroundColor: Colors.transparent),
      onPressed: isEnabled && onPressed != null
          ? () => _runAndKeepFocus(onPressed)
          : null,
      icon: Icon(icon),
    ),
  );

  Widget _toggle(
    String name,
    String label,
    IconData icon,
    Attribute<Object?> attribute,
  ) => _button(
    name,
    label,
    icon,
    () => controller.toggle(attribute),
    isSelected: controller.hasStyle(attribute),
  );

  Widget _styleMenu(BuildContext context) {
    final current = controller.textStyle;
    return MenuAnchor(
      menuChildren: [
        for (final style in NoteTextStyle.values)
          MenuItemButton(
            key: ValueKey('note-style-${style.name}'),
            leadingIcon: Icon(
              Symbols.check_rounded,
              color: style == current ? null : Colors.transparent,
            ),
            onPressed: () =>
                _runAndKeepFocus(() => controller.applyTextStyle(style)),
            child: Text(style.label),
          ),
      ],
      builder: (context, menu, _) => TextButton.icon(
        key: const ValueKey('note-style'),
        iconAlignment: IconAlignment.end,
        icon: const Icon(Symbols.arrow_drop_down_rounded),
        onPressed: !isEnabled
            ? null
            : () => menu.isOpen ? menu.close() : menu.open(),
        label: Text(
          current.label,
          semanticsLabel: 'Text style: ${current.label}',
        ),
      ),
    );
  }
}
