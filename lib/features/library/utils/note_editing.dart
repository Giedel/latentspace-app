// The paste settings are the only way to keep pasted text to the looks a note
// can have, and the package still calls them experimental.
// ignore_for_file: experimental_member_use

import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_quill/quill_delta.dart';

import '../../../core/database/app_database.dart' show Note;
import '../../../core/notes/note_document.dart';

/// The looks a whole line can have in the style menu of the editor.
enum NoteTextStyle {
  normal('Normal text', null),
  title('Large title', 1),
  section('Section', 2),
  subhead('Subhead', 3),
  small('Small text', null);

  const NoteTextStyle(this.label, this.headerLevel);

  final String label;
  final int? headerLevel;
}

/// The text of [note] with its formatting. A note without any is plain text,
/// also when that text looks like Markdown.
NoteDocument noteDocumentOf(Note? note) {
  final richContent = note?.richContent;
  if (richContent != null) {
    try {
      return NoteDocument.fromDelta(richContent);
    } on FormatException {
      // The plain text is still there.
    }
  }
  return NoteDocument([
    for (final line in (note?.content ?? '').split('\n'))
      NoteLine([NoteSpan(line)]),
  ]);
}

/// Conversions and edits of the note that is open in the editor.
extension NoteEditing on QuillController {
  static final _highlight = BackgroundAttribute(NoteDocument.highlightValue);
  static const _small = SizeAttribute('small');

  /// The inline looks of the toolbar.
  static Attribute<Object?> attributeOf(NoteStyle style) => switch (style) {
    NoteStyle.bold => Attribute.bold,
    NoteStyle.italic => Attribute.italic,
    NoteStyle.underline => Attribute.underline,
    NoteStyle.strike => Attribute.strikeThrough,
    NoteStyle.highlight => _highlight,
    NoteStyle.small => _small,
  };

  static QuillController create(NoteDocument note) => QuillController(
    document: _toQuill(note),
    selection: const TextSelection.collapsed(offset: 0),
    config: QuillControllerConfig(
      clipboardConfig: QuillClipboardConfig(
        // Only looks that a note can have, so nothing vanishes when it is
        // saved. Pictures cannot be stored.
        onRichTextPaste: (delta, _) async => Delta.fromJson(
          jsonDecode(
            NoteDocument.fromDelta(jsonEncode(delta.toJson())).toDelta(),
          ) as List,
        ),
        onImagePaste: (_) async => null,
        onGifPaste: (_) async => null,
      ),
    ),
  );

  static Document _toQuill(NoteDocument note) =>
      Document.fromJson(jsonDecode(note.toDelta()) as List);

  NoteDocument get note =>
      NoteDocument.fromDelta(jsonEncode(document.toDelta().toJson()));

  void showNote(NoteDocument note) => document = _toQuill(note);

  bool hasStyle(Attribute<Object?> attribute) =>
      getSelectionStyle().attributes[attribute.key]?.value == attribute.value;

  void toggle(Attribute<Object?> attribute) => formatSelection(
    hasStyle(attribute) ? Attribute.clone(attribute, null) : attribute,
  );

  NoteTextStyle get textStyle {
    final level = getSelectionStyle().attributes[Attribute.header.key]?.value;
    if (level is int) {
      return NoteTextStyle.values.firstWhere(
        (style) => style.headerLevel == level,
        orElse: () => NoteTextStyle.subhead,
      );
    }
    return hasStyle(_small) ? NoteTextStyle.small : NoteTextStyle.normal;
  }

  /// Gives the selected lines the look of [style].
  void applyTextStyle(NoteTextStyle style) {
    formatSelection(HeaderAttribute(level: style.headerLevel));
    final (:start, :end) = _selectedLines;
    final size = style == NoteTextStyle.small
        ? _small
        : const SizeAttribute(null);
    if (end > start) formatText(start, end - start, size);
    // For what is typed next, also on an empty line.
    if (selection.isCollapsed) formatSelection(size);
  }

  /// The text of the line with the cursor, when it is an open checklist item.
  String? get openChecklistItem {
    if (!hasStyle(Attribute.unchecked)) return null;
    final (:start, :end) = _selectedLines;
    final text = document.toPlainText().substring(start, end).trim();
    return text.isEmpty || text.contains('\n') ? null : text;
  }

  void insertDivider() {
    final (:start, :end) = _selectedLines;
    var at = selection.end;
    final isLineEmpty = start == end;
    if (!isLineEmpty) {
      at = end;
      replaceText(at, 0, '\n', null);
      at++;
    }
    // The line of a divider has no look of its own.
    formatText(at, 0, const HeaderAttribute());
    formatText(at, 0, Attribute.clone(Attribute.list, null));
    formatText(at, 0, Attribute.clone(Attribute.blockQuote, null));
    replaceText(at, 0, const BlockEmbed('divider', 'hr'), null);
    replaceText(at + 1, 0, '\n', TextSelection.collapsed(offset: at + 2));
  }

  /// From the start of the first selected line to the end of the last one.
  ({int start, int end}) get _selectedLines {
    final text = document.toPlainText();
    final first = selection.start.clamp(0, text.length - 1);
    final last = selection.end.clamp(first, text.length - 1);
    return (
      start: first == 0 ? 0 : text.lastIndexOf('\n', first - 1) + 1,
      end: text.indexOf('\n', last),
    );
  }
}
