import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/research/fetch_result.dart';
import 'package:latentspace/core/research/research_service.dart';
import 'package:latentspace/core/research/research_source.dart';
import 'package:latentspace/core/research/web_page_fetcher.dart';
import 'package:latentspace/core/research/web_search.dart';

import 'research_test_fakes.dart';

const _articlePage = '''
<html>
<head><title>Page Title</title></head>
<body>
  <article>
    <h1>Page Title</h1>
    <p>Useful content.</p>
  </article>
</body>
</html>
''';

void main() {
  final now = DateTime.utc(2026, 12, 23, 5, 7, 9);

  ResearchService buildService({
    FakeWebSearchProvider? provider,
    FakeResearchHttpClient? client,
  }) {
    return ResearchService(
      provider ?? FakeWebSearchProvider(),
      ResearchSourceReader(
        fetcher: WebPageFetcher(
          client:
              client ??
              FakeResearchHttpClient(
                (uri, headers) async => textResponse(_articlePage),
              ),
          hostResolver: FakeHostResolver({
            'example.com': [publicAddress],
          }),
        ),
        clock: () => now,
      ),
      clock: () => now,
    );
  }

  WebSearchResult result(String title, String url) => WebSearchResult(
    title: title,
    url: Uri.parse(url),
    snippet: 'Snippet for $title.',
  );

  group('search', () {
    test(
      'keeps provider order and records a source for every result',
      () async {
        final provider = FakeWebSearchProvider(
          results: [
            result('First', 'https://example.com/one'),
            result('Second', 'https://example.com/two'),
          ],
        );

        final report = await buildService(provider: provider).search('dart');

        expect(report.query, 'dart');
        expect(report.results.map((r) => r.url), [
          Uri.parse('https://example.com/one'),
          Uri.parse('https://example.com/two'),
        ]);
        expect(report.sources, hasLength(2));
        final first = report.sources.first;
        expect(first.query, 'dart');
        expect(first.title, 'First');
        expect(first.requestedUrl, Uri.parse('https://example.com/one'));
        expect(first.finalUrl, Uri.parse('https://example.com/one'));
        expect(first.snippet, 'Snippet for First.');
        expect(first.fetchedAt, now);
        expect(first.truncated, isFalse);
        expect(first.content, isEmpty);
      },
    );

    test('trims the query before searching', () async {
      final provider = FakeWebSearchProvider();

      final report = await buildService(provider: provider).search('  dart  ');

      expect(provider.queries, ['dart']);
      expect(report.query, 'dart');
    });

    test('applies the limit to the provider results', () async {
      final provider = FakeWebSearchProvider(
        results: [
          result('First', 'https://example.com/one'),
          result('Second', 'https://example.com/two'),
          result('Third', 'https://example.com/three'),
        ],
      );

      final report = await buildService(provider: provider)
          .search('dart', limit: 2);

      expect(report.results.map((r) => r.title), ['First', 'Second']);
      expect(report.sources.map((s) => s.title), ['First', 'Second']);
      expect(provider.queries, hasLength(1));
    });

    test('rejects a non-positive limit', () async {
      final provider = FakeWebSearchProvider();

      await expectLater(
        buildService(provider: provider).search('dart', limit: 0),
        throwsArgumentError,
      );
      expect(provider.queries, isEmpty);
    });

    test('propagates typed fetch failures unchanged', () async {
      final provider = FakeWebSearchProvider(
        failure: const FetchException(FetchFailureKind.timeout),
      );

      await expectLater(
        buildService(provider: provider).search('dart'),
        throwsA(
          isA<FetchException>().having(
            (error) => error.kind,
            'kind',
            FetchFailureKind.timeout,
          ),
        ),
      );
    });
  });

  group('read', () {
    test('reads a page into a source record through the reader', () async {
      final record = await buildService().read(
        query: 'dart',
        url: Uri.parse('https://example.com/page'),
      );

      expect(record.query, 'dart');
      expect(record.title, 'Page Title');
      expect(record.requestedUrl, Uri.parse('https://example.com/page'));
      expect(record.finalUrl, Uri.parse('https://example.com/page'));
      expect(record.content, 'Page Title\nUseful content.');
      expect(record.truncated, isFalse);
      expect(record.fetchedAt, now);
    });

    test('passes search context to the reader', () async {
      final record = await buildService().read(
        query: 'dart',
        url: Uri.parse('https://example.com/page'),
        title: 'Search title',
        snippet: 'Search snippet.',
      );

      expect(record.title, 'Search title');
      expect(record.snippet, 'Search snippet.');
    });
  });
}
