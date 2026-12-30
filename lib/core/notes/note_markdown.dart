import 'note_document.dart';

/// Turns a formatted note into Markdown and back without losing a look.
///
/// Each line of the note is one line of Markdown. Markdown has no underline or
/// small text, so those are written as the tags `<u>` and `<small>`. Text that
/// only looks like Markdown is escaped, but only where it is needed, because a
/// model copies the escapes otherwise.
abstract final class NoteMarkdown {
  static const _maxIndent = 5;

  /// Short forms, for whole words. Longer ones come first.
  static const _tokens = {
    '**': NoteStyle.bold,
    '~~': NoteStyle.strike,
    '==': NoteStyle.highlight,
    '*': NoteStyle.italic,
    '_': NoteStyle.italic,
  };

  /// Forms that work inside a word too.
  static const _tags = {
    'b': NoteStyle.bold,
    'i': NoteStyle.italic,
    'u': NoteStyle.underline,
    's': NoteStyle.strike,
    'mark': NoteStyle.highlight,
    'small': NoteStyle.small,
  };

  static final _divider = RegExp(r'^\s*(-{3,}|\*{3,}|_{3,})\s*$');
  static final _heading = RegExp(r'^(#{1,6}) (.*)$');
  static final _checkItem = RegExp(
    r'^(\s*)(?:[-*+]\s+)?\[([ xX])\](?: (.*))?$',
  );
  static final _bulletItem = RegExp(r'^(\s*)[-*+] (.*)$');
  static final _numberItem = RegExp(r'^(\s*)\d{1,9}[.)] (.*)$');
  static final _quote = RegExp(r'^> ?(.*)$');
  static final _markerStart = RegExp(r'^\s*(?:\d+(?=[.)]))?');
  static final _openTag = RegExp(r'<(b|i|u|s|mark|small)>');
  static final _wordCharacter = RegExp(r'[\p{L}\p{N}]', unicode: true);
  static const _escapable = r'\*_~=<>#-+.)[';

  static NoteDocument decode(String markdown) => NoteDocument([
    for (final line in markdown.split(RegExp(r'\r\n|\r|\n'))) _decodeLine(line),
  ]);

  static String encode(NoteDocument document) {
    final numbers = List.filled(_maxIndent + 1, 0);
    final lines = <String>[];
    for (final line in document.lines) {
      // A list goes on after deeper items, and ends with any other line.
      final isNumbered = line.kind == NoteLineKind.numbered;
      final keptLevels = line.kind.isList
          ? line.indent + (isNumbered ? 1 : 0)
          : 0;
      numbers.fillRange(keptLevels, numbers.length, 0);
      if (isNumbered) numbers[line.indent]++;
      lines.add(_encodeLine(line, isNumbered ? numbers[line.indent] : 0));
    }
    return lines.join('\n');
  }

  static NoteLine _decodeLine(String line) {
    if (_divider.hasMatch(line)) {
      return NoteLine(const [], kind: NoteLineKind.divider);
    }
    if (_heading.firstMatch(line) case final match?) {
      return NoteLine(
        _decodeSpans(match[2]!),
        kind: switch (match[1]!.length) {
          1 => NoteLineKind.title,
          2 => NoteLineKind.section,
          _ => NoteLineKind.subhead,
        },
      );
    }
    if (_checkItem.firstMatch(line) case final match?) {
      return _listItem(
        match[2] == ' ' ? NoteLineKind.todo : NoteLineKind.done,
        match[1]!,
        match[3] ?? '',
      );
    }
    if (_bulletItem.firstMatch(line) case final match?) {
      return _listItem(NoteLineKind.bullet, match[1]!, match[2]!);
    }
    if (_numberItem.firstMatch(line) case final match?) {
      return _listItem(NoteLineKind.numbered, match[1]!, match[2]!);
    }
    if (_quote.firstMatch(line) case final match?) {
      return NoteLine(_decodeSpans(match[1]!), kind: NoteLineKind.quote);
    }
    return NoteLine(_decodeSpans(line));
  }

  static NoteLine _listItem(NoteLineKind kind, String space, String text) =>
      NoteLine(
        _decodeSpans(text),
        kind: kind,
        indent: (space.replaceAll('\t', '  ').length ~/ 2).clamp(0, _maxIndent),
      );

  static String _encodeLine(NoteLine line, int number) {
    final prefix =
        '  ' * line.indent +
        switch (line.kind) {
          NoteLineKind.text => '',
          NoteLineKind.title => '# ',
          NoteLineKind.section => '## ',
          NoteLineKind.subhead => '### ',
          NoteLineKind.bullet => '- ',
          NoteLineKind.numbered => '$number. ',
          NoteLineKind.todo => '- [ ] ',
          NoteLineKind.done => '- [x] ',
          NoteLineKind.quote => '> ',
          NoteLineKind.divider => '---',
        };
    // The most readable form that is read back as the same line.
    late String encoded;
    for (final (:isEscaped, :hasTokens) in _forms) {
      final body = _encodeSpans(
        line.spans,
        isEscaped: isEscaped,
        hasTokens: hasTokens,
      );
      // Text that starts like a list or heading.
      final marker = _markerStart.firstMatch(body)!.end;
      for (final text in [body, body.replaceRange(marker, marker, r'\')]) {
        encoded = '$prefix$text';
        if (_isSame(_decodeLine(encoded), line)) return encoded;
      }
    }
    return encoded;
  }

  static const _forms = [
    (isEscaped: false, hasTokens: true),
    (isEscaped: true, hasTokens: true),
    (isEscaped: true, hasTokens: false),
  ];

  static bool _isSame(NoteLine a, NoteLine b) {
    if (a.kind != b.kind ||
        a.indent != b.indent ||
        a.spans.length != b.spans.length) {
      return false;
    }
    for (var i = 0; i < a.spans.length; i++) {
      if (a.spans[i].text != b.spans[i].text ||
          !a.spans[i].hasLookOf(b.spans[i])) {
        return false;
      }
    }
    return true;
  }

  static String _encodeSpans(
    List<NoteSpan> spans, {
    required bool isEscaped,
    required bool hasTokens,
  }) {
    final buffer = StringBuffer();
    var isAfterToken = false;
    for (var i = 0; i < spans.length; i++) {
      final NoteSpan(:text, :styles) = spans[i];
      final isWhole =
          text.trim() == text &&
          (i == 0 || !_endsInWord(spans[i - 1].text)) &&
          (i == spans.length - 1 || !_startsWithWord(spans[i + 1].text));
      final useTokens = hasTokens && isWhole && !isAfterToken;
      var open = '';
      var close = '';
      for (final style in NoteStyle.values) {
        if (!styles.contains(style)) continue;
        final token = useTokens ? _tokenOf(style) : null;
        final tag = _tagOf(style);
        open += token ?? '<$tag>';
        close = (token ?? '</$tag>') + close;
      }
      buffer.write('$open${isEscaped ? _escape(text) : text}$close');
      isAfterToken = styles.isNotEmpty && useTokens;
    }
    return buffer.toString();
  }

  static String? _tokenOf(NoteStyle style) => switch (style) {
    NoteStyle.bold => '**',
    NoteStyle.italic => '_',
    NoteStyle.strike => '~~',
    NoteStyle.highlight => '==',
    NoteStyle.underline || NoteStyle.small => null,
  };

  static String _tagOf(NoteStyle style) =>
      _tags.entries.firstWhere((entry) => entry.value == style).key;

  static String _escape(String text) =>
      text.replaceAllMapped(RegExp(r'[\\*_~=<]'), (match) => '\\${match[0]}');

  static List<NoteSpan> _decodeSpans(
    String text, [
    Set<NoteStyle> styles = const {},
  ]) {
    final spans = <NoteSpan>[];
    final plain = StringBuffer();
    void endPlain() {
      if (plain.isNotEmpty) spans.add(NoteSpan(plain.toString(), styles));
      plain.clear();
    }

    var i = 0;
    while (i < text.length) {
      if (_isEscape(text, i)) {
        plain.write(text[i + 1]);
        i += 2;
        continue;
      }
      if (_styledAt(text, i) case final styled?) {
        endPlain();
        spans.addAll(_decodeSpans(styled.inner, {...styles, styled.style}));
        i = styled.end;
        continue;
      }
      plain.write(text[i]);
      i++;
    }
    endPlain();
    return spans;
  }

  static bool _isEscape(String text, int index) =>
      text[index] == r'\' &&
      index + 1 < text.length &&
      _escapable.contains(text[index + 1]);

  /// The styled text that starts at [start], or null when there is none.
  static ({NoteStyle style, String inner, int end})? _styledAt(
    String text,
    int start,
  ) {
    if (_openTag.matchAsPrefix(text, start) case final match?) {
      final close = '</${match[1]}>';
      final end = _find(text, close, match.end, (_) => true);
      if (end == null) return null;
      return (
        style: _tags[match[1]]!,
        inner: text.substring(match.end, end),
        end: end + close.length,
      );
    }
    for (final MapEntry(key: token, value: style) in _tokens.entries) {
      if (!text.startsWith(token, start)) continue;
      final from = start + token.length;
      final isOpening =
          !_endsInWord(text.substring(0, start)) &&
          // Not in names such as `__init__`.
          (token != '_' ||
              !text.startsWith('_', from) &&
                  !text.substring(0, start).endsWith('_')) &&
          from < text.length &&
          text[from].trim().isNotEmpty;
      if (!isOpening) return null;
      final end = _find(text, token, from, (index) {
        final after = index + token.length;
        return index > from &&
            text[index - 1].trim().isNotEmpty &&
            !_startsWithWord(text.substring(after)) &&
            // In `***a***` the last two close the first two.
            !text.startsWith(token[0], after);
      });
      if (end == null) return null;
      return (
        style: style,
        inner: text.substring(from, end),
        end: end + token.length,
      );
    }
    return null;
  }

  static int? _find(
    String text,
    String token,
    int from,
    bool Function(int index) fits,
  ) {
    for (var i = from; i < text.length; i++) {
      if (_isEscape(text, i)) {
        i++;
      } else if (text.startsWith(token, i) && fits(i)) {
        return i;
      }
    }
    return null;
  }

  static bool _endsInWord(String text) =>
      text.isNotEmpty &&
      _wordCharacter.hasMatch(String.fromCharCode(text.runes.last));

  static bool _startsWithWord(String text) =>
      text.isNotEmpty &&
      _wordCharacter.hasMatch(String.fromCharCode(text.runes.first));
}
