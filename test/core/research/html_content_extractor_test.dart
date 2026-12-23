import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/research/html_content_extractor.dart';

void main() {
  const extractor = HtmlContentExtractor();

  group('article pages', () {
    test('extracts an article and drops page chrome', () {
      const html = '''
<!DOCTYPE html>
<html>
<head><title>Understanding Search</title><style>body { color: red; }</style></head>
<body>
  <header><nav><a href="/">Home</a> <a href="/about">About</a></nav></header>
  <article>
    <h1>Understanding Search</h1>
    <p>Search finds pages that match a query.</p>
    <p>Extraction keeps only the useful text.</p>
    <script>window.tracker = 'do not keep me';</script>
  </article>
  <footer>Copyright 2026</footer>
</body>
</html>
''';

      final content = extractor.extract(html);

      expect(content.title, 'Understanding Search');
      expect(
        content.text,
        'Understanding Search\n'
        'Search finds pages that match a query.\n'
        'Extraction keeps only the useful text.',
      );
      expect(content.truncated, isFalse);
    });

    test('prefers the richest article when several exist', () {
      const html = '''
<body>
  <article><h2>Short card</h2><p>Tiny.</p></article>
  <article>
    <h2>Long read</h2>
    <p>This paragraph is long enough to win the comparison.</p>
  </article>
</body>
''';

      final content = extractor.extract(html);

      expect(content.text, startsWith('Long read'));
      expect(content.text, contains('long enough to win'));
    });
  });

  group('main pages', () {
    test('falls back to main and removes aside inside it', () {
      const html = '''
<html>
<head><title>Docs</title></head>
<body>
  <nav>Menu</nav>
  <main>
    <h1>Docs</h1>
    <p>Main content lives here.</p>
    <aside><p>Sidebar ad</p></aside>
  </main>
</body>
</html>
''';

      final content = extractor.extract(html);

      expect(content.title, 'Docs');
      expect(content.text, 'Docs\nMain content lives here.');
    });
  });

  group('blog posts', () {
    test('keeps the post and drops nav, sidebar and footer', () {
      const html = '''
<html>
<head><title>My Blog Post</title></head>
<body>
  <header><nav><a href="/">Home</a></nav></header>
  <main>
    <aside class="sidebar"><h2>Recent posts</h2><ul><li>Other post</li></ul></aside>
    <article>
      <h1>My Blog Post</h1>
      <p>First paragraph of the post.</p>
      <p>Second paragraph with <em>emphasis</em>.</p>
    </article>
  </main>
  <footer>Copyright 2026</footer>
</body>
</html>
''';

      final content = extractor.extract(html);

      expect(
        content.text,
        'My Blog Post\n'
        'First paragraph of the post.\n'
        'Second paragraph with emphasis.',
      );
      expect(content.text, isNot(contains('Recent posts')));
      expect(content.text, isNot(contains('Copyright')));
    });
  });

  group('div soup', () {
    test('extracts readable text without article or main', () {
      const html = '''
<html>
<head><title>Soup</title></head>
<body>
  <div class="top"><div class="menu">Skip me?</div></div>
  <div id="content">
    <div><h2>Heading</h2></div>
    <div><p>First block.</p><p>Second block.</p></div>
  </div>
</body>
</html>
''';

      final content = extractor.extract(html);

      expect(content.text, contains('Heading'));
      expect(content.text, contains('First block.'));
      expect(content.text, contains('Second block.'));
    });
  });

  group('normalization', () {
    test('collapses whitespace and strips control characters', () {
      const html =
          '<body><p>  Lots \t of\n\n space \u0000\u0007 here  </p>'
          '<p>Next\u000bline</p></body>';

      final content = extractor.extract(html);

      expect(content.text, 'Lots of space here\nNextline');
    });

    test('keeps text separated by block elements on separate lines', () {
      const html =
          '<body><div>One</div><div>Two</div><span>Three</span></body>';

      expect(extractor.extract(html).text, 'One\nTwo\nThree');
    });

    test('turns br into a line break', () {
      expect(extractor.extract('<p>One<br>Two</p>').text, 'One\nTwo');
    });
  });

  group('nesting budget', () {
    test('rejects extremely deep nesting quickly instead of parsing it', () {
      final html = '${'<div>' * 10000}deep text${'</div>' * 10000}';

      final stopwatch = Stopwatch()..start();
      final content = extractor.extract(html);
      stopwatch.stop();

      expect(content.text, isEmpty);
      expect(content.truncated, isTrue);
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 5)));
    });

    test('rejects deep nesting at the full fetch size cap', () {
      final html = '<div>' * 400000;

      final stopwatch = Stopwatch()..start();
      final content = extractor.extract(html);
      stopwatch.stop();

      expect(content.text, isEmpty);
      expect(content.truncated, isTrue);
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 5)));
    });

    test('rejects markup that exceeds the tag count budget', () {
      final html = '<br>' * (HtmlContentExtractor.maxTagCount + 1);

      final content = extractor.extract(html);

      expect(content.text, isEmpty);
      expect(content.truncated, isTrue);
    });

    test('still extracts a page nested up to the budget', () {
      const depth = HtmlContentExtractor.maxTagDepth - 2;
      final html = '${'<div>' * depth}Nested text${'</div>' * depth}';

      final content = extractor.extract(html);

      expect(content.text, 'Nested text');
      expect(content.truncated, isFalse);
    });

    test('does not count tags inside comments or scripts', () {
      final html =
          '<!-- ${'<div>' * 1000} -->'
          '<script>var template = "${'<div>' * 1000}";</script>'
          '<p>Visible text</p>';

      final content = extractor.extract(html);

      expect(content.text, 'Visible text');
    });
  });

  group('safety', () {
    test('returns empty text for an empty page', () {
      final content = extractor.extract('');

      expect(content.text, isEmpty);
      expect(content.title, isEmpty);
      expect(content.truncated, isFalse);
    });

    test('returns empty text for a whitespace-only page', () {
      expect(extractor.extract('   \n\t  ').text, isEmpty);
    });

    test('returns empty text for markup without any text', () {
      final content = extractor.extract(
        '<div><span></span><script>var x = 1;</script></div>',
      );

      expect(content.text, isEmpty);
    });

    test('does not throw on malformed markup with text', () {
      const html = '<html><body><p>Hello <b>world<div></p><<<<script';

      final content = extractor.extract(html);

      expect(content.text, contains('Hello world'));
    });

    test('truncates very long text and reports it', () {
      const short = HtmlContentExtractor(maxCharacters: 10);
      final content = short.extract('<p>0123456789abcdef</p>');

      expect(content.text, '0123456789');
      expect(content.truncated, isTrue);
    });
  });
}
