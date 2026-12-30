import 'dart:convert';

import 'note_markdown.dart';

/// How one line of a note looks.
enum NoteLineKind {
  text,
  title,
  section,
  subhead,
  bullet,
  numbered,
  todo,
  done,
  quote,
  divider;

  bool get isList => switch (this) {
    bullet || numbered || todo || done => true,
    _ => false,
  };
}

/// How a piece of text inside a line looks.
enum NoteStyle { bold, italic, underline, strike, highlight, small }

/// Text with one look.
class NoteSpan {
  const NoteSpan(this.text, [this.styles = const {}]);

  final String text;
  final Set<NoteStyle> styles;

  bool hasLookOf(NoteSpan other) =>
      styles.length == other.styles.length && styles.containsAll(other.styles);
}

/// One line of a note.
class NoteLine {
  NoteLine(
    Iterable<NoteSpan> spans, {
    this.kind = NoteLineKind.text,
    this.indent = 0,
  }) : spans = List.unmodifiable(_merged(spans));

  final NoteLineKind kind;

  /// How deep a list item is nested. 0 for every other kind.
  final int indent;
  final List<NoteSpan> spans;

  String get text => spans.map((span) => span.text).join();

  /// Joins neighbours that look the same, so equal lines have equal spans.
  static List<NoteSpan> _merged(Iterable<NoteSpan> spans) {
    final merged = <NoteSpan>[];
    for (final span in spans) {
      if (span.text.isEmpty) continue;
      if (merged.isNotEmpty && merged.last.hasLookOf(span)) {
        final last = merged.removeLast();
        merged.add(NoteSpan(last.text + span.text, last.styles));
      } else {
        merged.add(span);
      }
    }
    return merged;
  }
}

/// The formatted text of a note.
///
/// It is stored as Quill Delta JSON next to the plain text. The assistant
/// reads and writes it as Markdown, see [NoteMarkdown].
class NoteDocument {
  NoteDocument(Iterable<NoteLine> lines) : lines = List.unmodifiable(lines);

  factory NoteDocument.fromMarkdown(String markdown) =>
      NoteMarkdown.decode(markdown);

  /// Reads stored Delta JSON. Looks this app does not have are left out.
  ///
  /// Throws [FormatException] when [json] is not a Delta. The message never
  /// contains note text.
  factory NoteDocument.fromDelta(String json) {
    final Object? operations;
    try {
      operations = jsonDecode(json);
    } on FormatException {
      throw _invalid;
    }
    if (operations is! List) throw _invalid;

    final lines = <NoteLine>[];
    var spans = <NoteSpan>[];
    var isAfterDivider = false;
    for (final operation in operations) {
      if (operation is! Map) throw _invalid;
      final attributes = operation['attributes'] ?? const <String, Object?>{};
      if (attributes is! Map) throw _invalid;
      switch (operation['insert']) {
        case final String text:
          final parts = text.split('\n');
          for (var i = 0; i < parts.length; i++) {
            if (parts[i].isNotEmpty) {
              spans.add(NoteSpan(parts[i], _stylesOf(attributes)));
            }
            if (i == parts.length - 1) break;
            // The line end after a divider belongs to it.
            if (spans.isNotEmpty || !isAfterDivider) {
              lines.add(_lineOf(spans, attributes));
            }
            spans = [];
            isAfterDivider = false;
          }
        case {'divider': _}:
          if (spans.isNotEmpty) lines.add(NoteLine(spans));
          spans = [];
          lines.add(NoteLine(const [], kind: NoteLineKind.divider));
          isAfterDivider = true;
        case Map():
          break;
        default:
          throw _invalid;
      }
    }
    if (spans.isNotEmpty) lines.add(NoteLine(spans));
    return NoteDocument(lines);
  }

  static const _invalid = FormatException('Invalid note formatting');

  /// The attribute value of highlighted text. The app shows the colour of its
  /// theme instead.
  static const highlightValue = '#fff3a3';

  static const _maxIndent = 5;

  final List<NoteLine> lines;

  /// What search, previews and the title use.
  String get plainText => lines.map((line) => line.text).join('\n');

  bool get isFormatted => lines.any(
    (line) =>
        line.kind != NoteLineKind.text ||
        line.spans.any((span) => span.styles.isNotEmpty),
  );

  String toMarkdown() => NoteMarkdown.encode(this);

  String toDelta() {
    final operations = <Map<String, Object?>>[];
    void add(Object insert, Map<String, Object?> attributes) => operations.add({
      'insert': insert,
      if (attributes.isNotEmpty) 'attributes': attributes,
    });
    for (final line in lines) {
      if (line.kind == NoteLineKind.divider) add({'divider': 'hr'}, const {});
      for (final span in line.spans) {
        add(span.text, {
          for (final style in NoteStyle.values)
            if (span.styles.contains(style))
              _attributeOf(style).$1: _attributeOf(style).$2,
        });
      }
      add('\n', _lineAttributes(line));
    }
    // A Delta document always has a line.
    if (operations.isEmpty) add('\n', const {});
    return jsonEncode(operations);
  }

  static (String, Object) _attributeOf(NoteStyle style) => switch (style) {
    NoteStyle.bold => ('bold', true),
    NoteStyle.italic => ('italic', true),
    NoteStyle.underline => ('underline', true),
    NoteStyle.strike => ('strike', true),
    NoteStyle.highlight => ('background', highlightValue),
    NoteStyle.small => ('size', 'small'),
  };

  static Set<NoteStyle> _stylesOf(Map<Object?, Object?> attributes) => {
    if (attributes['bold'] == true) NoteStyle.bold,
    if (attributes['italic'] == true) NoteStyle.italic,
    if (attributes['underline'] == true) NoteStyle.underline,
    if (attributes['strike'] == true) NoteStyle.strike,
    if (attributes['background'] != null) NoteStyle.highlight,
    if (attributes['size'] == 'small') NoteStyle.small,
  };

  static Map<String, Object?> _lineAttributes(NoteLine line) => {
    ...switch (line.kind) {
      NoteLineKind.title => const {'header': 1},
      NoteLineKind.section => const {'header': 2},
      NoteLineKind.subhead => const {'header': 3},
      NoteLineKind.bullet => const {'list': 'bullet'},
      NoteLineKind.numbered => const {'list': 'ordered'},
      NoteLineKind.todo => const {'list': 'unchecked'},
      NoteLineKind.done => const {'list': 'checked'},
      NoteLineKind.quote => const {'blockquote': true},
      NoteLineKind.text || NoteLineKind.divider => const {},
    },
    if (line.kind.isList && line.indent > 0) 'indent': line.indent,
  };

  static NoteLine _lineOf(
    List<NoteSpan> spans,
    Map<Object?, Object?> attributes,
  ) {
    final kind = switch ((attributes['header'], attributes['list'])) {
      (1, _) => NoteLineKind.title,
      (2, _) => NoteLineKind.section,
      (int(), _) => NoteLineKind.subhead,
      (_, 'bullet') => NoteLineKind.bullet,
      (_, 'ordered') => NoteLineKind.numbered,
      (_, 'unchecked') => NoteLineKind.todo,
      (_, 'checked') => NoteLineKind.done,
      _ when attributes['blockquote'] == true => NoteLineKind.quote,
      _ => NoteLineKind.text,
    };
    final indent = attributes['indent'];
    return NoteLine(
      spans,
      kind: kind,
      indent: kind.isList && indent is int ? indent.clamp(0, _maxIndent) : 0,
    );
  }
}
