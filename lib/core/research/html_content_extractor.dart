import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

/// Main content pulled out of an HTML page.
///
/// [text] is normalized plain text with boilerplate removed; [truncated] says
/// whether it was cut at the extractor's character cap.
class ExtractedContent {
  const ExtractedContent({
    required this.title,
    required this.text,
    required this.truncated,
  });

  /// Document title, falling back to the first heading of the main content.
  final String title;

  /// Readable main text, one block per line.
  final String text;

  /// Whether [text] was cut at the character cap.
  final bool truncated;
}

/// Turns an HTML page into readable main content.
///
/// The extractor never throws: malformed or empty pages produce an empty
/// result. Scripts, styles, navigation and other chrome are dropped, then
/// `<article>` or `<main>` is preferred over the rest of the body.
///
/// Pathological markup is rejected before parsing: a cheap pre-scan bounds
/// the tag count and the nesting depth, because the HTML parser is
/// super-linear in depth. Pages over a budget produce an empty result marked
/// [ExtractedContent.truncated] instead of burning CPU or overflowing the
/// stack.
class HtmlContentExtractor {
  const HtmlContentExtractor({this.maxCharacters = 20000})
    : assert(maxCharacters > 0);

  /// Hard cap for the returned text.
  final int maxCharacters;

  /// Maximum tag nesting depth accepted before parsing.
  ///
  /// Real pages nest a few dozen levels; the HTML parser costs grow
  /// super-linearly with depth, so deeper markup is rejected.
  static const int maxTagDepth = 256;

  /// Maximum number of tags accepted before parsing.
  ///
  /// The fetch layer caps responses at 2 MiB, so this only rejects
  /// machine-generated markup that is dense in tiny tags.
  static const int maxTagCount = 200000;

  /// Elements that never open a nesting level.
  static const _voidTags = {
    'area',
    'base',
    'br',
    'col',
    'embed',
    'hr',
    'img',
    'input',
    'link',
    'meta',
    'param',
    'source',
    'track',
    'wbr',
  };

  static const _boilerplateTags = {
    'script',
    'style',
    'noscript',
    'template',
    'nav',
    'header',
    'footer',
    'aside',
    'iframe',
    'svg',
    'canvas',
    'form',
    'button',
    'input',
    'select',
    'textarea',
  };

  static const _blockTags = {
    'address',
    'article',
    'blockquote',
    'dd',
    'div',
    'dl',
    'dt',
    'figcaption',
    'figure',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'hr',
    'li',
    'main',
    'ol',
    'p',
    'pre',
    'section',
    'table',
    'tbody',
    'td',
    'th',
    'thead',
    'tr',
    'ul',
  };

  static final _invisibleCharacters = RegExp(
    r'[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F-\u009F\u200B-\u200F\uFEFF]',
  );
  static final _lineBreaks = RegExp(r'\r\n|\r|\n|\u2028|\u2029');
  static final _horizontalSpace = RegExp(r'[ \t\u00A0]+');
  static final _anySpace = RegExp(r'[ \t\r\n\u00A0]+');

  /// Extracts the main content of [html].
  ExtractedContent extract(String html) {
    if (html.trim().isEmpty) {
      return const ExtractedContent(title: '', text: '', truncated: false);
    }
    if (!_withinTagBudget(html)) {
      return const ExtractedContent(title: '', text: '', truncated: true);
    }

    final Document document;
    try {
      document = html_parser.parse(html);
    } catch (_) {
      return const ExtractedContent(title: '', text: '', truncated: false);
    }

    for (final element in document.querySelectorAll(
      _boilerplateTags.join(','),
    )) {
      element.remove();
    }

    final root = _mainRoot(document);
    if (root == null) {
      return const ExtractedContent(title: '', text: '', truncated: false);
    }

    final title = _title(document, root);
    final text = _normalize(_collectText(root));
    if (text.length <= maxCharacters) {
      return ExtractedContent(title: title, text: text, truncated: false);
    }
    return ExtractedContent(
      title: title,
      text: text.substring(0, _safeCut(text)),
      truncated: true,
    );
  }

  /// Picks the richest `<article>`, else the richest `<main>`, else the body.
  Element? _mainRoot(Document document) {
    final article = _richest(document.querySelectorAll('article'));
    if (article != null) {
      return article;
    }
    final main = _richest(document.querySelectorAll('main'));
    if (main != null) {
      return main;
    }
    return document.body ?? document.documentElement;
  }

  /// The element with the most text among [elements], if any has text.
  Element? _richest(List<Element> elements) {
    Element? best;
    var bestLength = 0;
    for (final element in elements) {
      final length = _collectText(element).trim().length;
      if (length > bestLength) {
        best = element;
        bestLength = length;
      }
    }
    return best;
  }

  String _title(Document document, Element root) {
    final documentTitle = _normalize(
      document.querySelector('title')?.text ?? '',
    );
    if (documentTitle.isNotEmpty) {
      return documentTitle;
    }
    for (final heading in root.querySelectorAll('h1')) {
      final text = _normalize(heading.text);
      if (text.isNotEmpty) {
        return text;
      }
    }
    return '';
  }

  /// Walks the tree and puts block elements on their own lines.
  ///
  /// The walk uses an explicit stack, not recursion, so no document depth can
  /// overflow the call stack. Source line breaks collapse to spaces like HTML
  /// renders them, except inside `<pre>` where they are kept.
  String _collectText(Node root) {
    final buffer = StringBuffer();
    // Node to visit and whether it is inside <pre>; a null node closes a
    // block element (its trailing line break).
    final stack = <(Node?, bool)>[(root, false)];
    while (stack.isNotEmpty) {
      final (node, inPre) = stack.removeLast();
      if (node == null) {
        buffer.write('\n');
        continue;
      }
      if (node is Text) {
        buffer.write(inPre ? node.text : node.text.replaceAll(_anySpace, ' '));
        continue;
      }
      if (node is! Element) {
        continue;
      }
      final tag = node.localName ?? '';
      if (tag == 'br') {
        buffer.write('\n');
        continue;
      }
      final isBlock = _blockTags.contains(tag);
      if (isBlock) {
        buffer.write('\n');
        stack.add((null, inPre));
      }
      final childInPre = inPre || tag == 'pre';
      for (var index = node.nodes.length - 1; index >= 0; index--) {
        stack.add((node.nodes[index], childInPre));
      }
    }
    return buffer.toString();
  }

  /// Whether [html] stays within [maxTagCount] and [maxTagDepth].
  ///
  /// A bounded linear scan, not a parser: comments and the contents of
  /// script/style elements are skipped, void and self-closing tags open no
  /// level, and unmatched end tags never push the depth below zero.
  static bool _withinTagBudget(String html) {
    var depth = 0;
    var tags = 0;
    var index = 0;
    while (index < html.length) {
      final open = html.indexOf('<', index);
      if (open < 0) {
        return true;
      }
      if (html.startsWith('<!--', open)) {
        final end = html.indexOf('-->', open + 4);
        if (end < 0) {
          return true;
        }
        index = end + 3;
        continue;
      }
      var cursor = open + 1;
      final isEndTag =
          cursor < html.length && html.codeUnitAt(cursor) == _slash;
      if (isEndTag) {
        cursor++;
      }
      if (cursor >= html.length ||
          !_isTagNameStart(html.codeUnitAt(cursor))) {
        index = open + 1;
        continue;
      }
      final nameStart = cursor;
      while (cursor < html.length &&
          _isTagNameCharacter(html.codeUnitAt(cursor))) {
        cursor++;
      }
      final name = html.substring(nameStart, cursor).toLowerCase();
      final tagEnd = _tagEnd(html, cursor);
      if (tagEnd < 0) {
        return true;
      }
      tags++;
      if (tags > maxTagCount) {
        return false;
      }
      final selfClosing = html.codeUnitAt(tagEnd - 1) == _slash;
      if (isEndTag) {
        if (depth > 0) {
          depth--;
        }
      } else if (!selfClosing && !_voidTags.contains(name)) {
        depth++;
        if (depth > maxTagDepth) {
          return false;
        }
        if (name == 'script' || name == 'style') {
          final close = _indexOfAsciiCaseInsensitive(
            html,
            '</$name',
            tagEnd + 1,
          );
          if (close < 0) {
            return true;
          }
          index = close;
          continue;
        }
      }
      index = tagEnd + 1;
    }
    return true;
  }

  /// Index of the `>` that ends the tag starting at [from], or -1.
  static int _tagEnd(String html, int from) {
    var quote = 0;
    for (var index = from; index < html.length; index++) {
      final unit = html.codeUnitAt(index);
      if (quote != 0) {
        if (unit == quote) {
          quote = 0;
        }
      } else if (unit == _doubleQuote || unit == _singleQuote) {
        quote = unit;
      } else if (unit == _greaterThan) {
        return index;
      }
    }
    return -1;
  }

  static int _indexOfAsciiCaseInsensitive(
    String text,
    String pattern,
    int from,
  ) {
    final last = text.length - pattern.length;
    for (var index = from; index <= last; index++) {
      var matches = true;
      for (var offset = 0; offset < pattern.length; offset++) {
        if (_asciiLower(text.codeUnitAt(index + offset)) !=
            pattern.codeUnitAt(offset)) {
          matches = false;
          break;
        }
      }
      if (matches) {
        return index;
      }
    }
    return -1;
  }

  static int _asciiLower(int unit) =>
      unit >= 0x41 && unit <= 0x5A ? unit + 0x20 : unit;

  static bool _isTagNameStart(int unit) =>
      (unit >= 0x41 && unit <= 0x5A) || (unit >= 0x61 && unit <= 0x7A);

  static bool _isTagNameCharacter(int unit) =>
      _isTagNameStart(unit) ||
      (unit >= 0x30 && unit <= 0x39) ||
      unit == 0x2D ||
      unit == 0x5F ||
      unit == 0x3A ||
      unit == 0x2E;

  static const int _slash = 0x2F;
  static const int _greaterThan = 0x3E;
  static const int _doubleQuote = 0x22;
  static const int _singleQuote = 0x27;

  /// Strips control characters, collapses runs of space and drops empty lines.
  String _normalize(String raw) {
    final cleaned = raw.replaceAll(_invisibleCharacters, '');
    final lines = <String>[];
    for (final line in cleaned.split(_lineBreaks)) {
      final collapsed = line.replaceAll(_horizontalSpace, ' ').trim();
      if (collapsed.isNotEmpty) {
        lines.add(collapsed);
      }
    }
    return lines.join('\n');
  }

  /// Cut index that never splits a UTF-16 surrogate pair.
  int _safeCut(String text) {
    var end = maxCharacters;
    if (end < text.length && _isHighSurrogate(text.codeUnitAt(end - 1))) {
      end--;
    }
    return end;
  }

  static bool _isHighSurrogate(int codeUnit) =>
      codeUnit >= 0xD800 && codeUnit <= 0xDBFF;
}
