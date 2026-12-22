import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/research/fetch_result.dart';
import 'package:latentspace/core/research/html_content_extractor.dart';
import 'package:latentspace/core/research/research_source.dart';
import 'package:latentspace/core/research/web_page_fetcher.dart';

import 'research_test_fakes.dart';

const _articlePage = '''
<html>
<head><title>Page Title</title></head>
<body>
  <nav>Menu</nav>
  <article>
    <h1>Page Title</h1>
    <p>Useful content.</p>
  </article>
</body>
</html>
''';

void main() {
  WebPageFetcher buildFetcher(
    FakeResearchHttpClient client, {
    int maxResponseBytes = 2 * 1024 * 1024,
  }) {
    return WebPageFetcher(
      client: client,
      hostResolver: FakeHostResolver({
        'example.com': [publicAddress],
        'other.example': [otherPublicAddress],
      }),
      maxResponseBytes: maxResponseBytes,
    );
  }

  ResearchSourceReader buildReader(
    FakeResearchHttpClient client, {
    HtmlContentExtractor extractor = const HtmlContentExtractor(),
    DateTime? now,
    int maxResponseBytes = 2 * 1024 * 1024,
  }) {
    return ResearchSourceReader(
      fetcher: buildFetcher(client, maxResponseBytes: maxResponseBytes),
      extractor: extractor,
      clock: () => now ?? DateTime.utc(2026, 12, 23, 5, 7, 9),
    );
  }

  group('record', () {
    test('carries every source field', () {
      final record = ResearchSourceRecord(
        query: 'dart search',
        title: 'A result',
        requestedUrl: Uri.parse('https://example.com/start'),
        finalUrl: Uri.parse('https://example.com/final'),
        snippet: 'Short summary.',
        fetchedAt: DateTime.utc(2026, 12, 23, 5, 7, 9),
        truncated: true,
        content: 'Main text.',
      );

      expect(record.query, 'dart search');
      expect(record.title, 'A result');
      expect(record.requestedUrl, Uri.parse('https://example.com/start'));
      expect(record.finalUrl, Uri.parse('https://example.com/final'));
      expect(record.snippet, 'Short summary.');
      expect(record.fetchedAt, DateTime.utc(2026, 12, 23, 5, 7, 9));
      expect(record.truncated, isTrue);
      expect(record.content, 'Main text.');
    });
  });

  group('reader', () {
    test('reads a page into a record with request and final URLs', () async {
      final client = FakeResearchHttpClient((uri, headers) async {
        if (uri.path == '/start') {
          return redirectResponse('https://other.example/final#section');
        }
        return textResponse(_articlePage);
      });

      final record = await buildReader(client).read(
        query: 'dart search',
        url: Uri.parse('https://example.com/start'),
        title: 'Search title',
        snippet: 'Search snippet.',
      );

      expect(record.query, 'dart search');
      expect(record.title, 'Search title');
      expect(record.snippet, 'Search snippet.');
      expect(record.requestedUrl, Uri.parse('https://example.com/start'));
      expect(record.finalUrl, Uri.parse('https://other.example/final'));
      expect(record.fetchedAt, DateTime.utc(2026, 12, 23, 5, 7, 9));
      expect(record.truncated, isFalse);
      expect(record.content, 'Page Title\nUseful content.');
    });

    test('falls back to the extracted page title', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async => textResponse(_articlePage),
      );

      final record = await buildReader(
        client,
      ).read(query: 'dart search', url: Uri.parse('https://example.com/page'));

      expect(record.title, 'Page Title');
      expect(record.snippet, isEmpty);
    });

    test('flags truncation when the fetch body was cut', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async => textResponse(_articlePage),
      );

      final record = await buildReader(
        client,
        maxResponseBytes: 32,
      ).read(query: 'q', url: Uri.parse('https://example.com/page'));

      expect(record.truncated, isTrue);
    });

    test('flags truncation when extraction was cut', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async => textResponse(_articlePage),
      );

      final record = await buildReader(
        client,
        extractor: const HtmlContentExtractor(maxCharacters: 5),
      ).read(query: 'q', url: Uri.parse('https://example.com/page'));

      expect(record.content, 'Page ');
      expect(record.truncated, isTrue);
    });

    test('keeps an empty page safe', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async => textResponse(''),
      );

      final record = await buildReader(client)
          .read(query: 'q', url: Uri.parse('https://example.com/empty'));

      expect(record.content, isEmpty);
      expect(record.title, isEmpty);
      expect(record.truncated, isFalse);
    });

    test('rethrows the typed fetch error without host detail', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async => textResponse('gone', statusCode: 404),
      );

      await expectLater(
        buildReader(client)
            .read(query: 'q', url: Uri.parse('https://example.com/missing')),
        throwsA(
          isA<FetchException>()
              .having((e) => e.kind, 'kind', FetchFailureKind.httpErrorStatus)
              .having((e) => e.statusCode, 'statusCode', 404)
              .having(
                (e) => e.message,
                'message',
                isNot(contains('example.com')),
              ),
        ),
      );
    });
  });
}
