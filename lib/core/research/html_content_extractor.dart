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
class HtmlContentExtractor {
  const HtmlContentExtractor({this.maxCharacters = 20000})
    : assert(maxCharacters > 0);

  /// Hard cap for the returned text.
  final int maxCharacters;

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
  /// Source line breaks collapse to spaces like HTML renders them, except
  /// inside `<pre>` where they are kept.
  String _collectText(Node root) {
    final buffer = StringBuffer();
    void walk(Node node, {bool inPre = false}) {
      if (node is Text) {
        buffer.write(inPre ? node.text : node.text.replaceAll(_anySpace, ' '));
        return;
      }
      if (node is! Element) {
        return;
      }
      final tag = node.localName ?? '';
      if (tag == 'br') {
        buffer.write('\n');
        return;
      }
      final isBlock = _blockTags.contains(tag);
      if (isBlock) {
        buffer.write('\n');
      }
      for (final child in node.nodes) {
        walk(child, inPre: inPre || tag == 'pre');
      }
      if (isBlock) {
        buffer.write('\n');
      }
    }

    walk(root);
    return buffer.toString();
  }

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
