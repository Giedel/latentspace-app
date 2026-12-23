import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/tools/research/research_tool_support.dart';
import 'package:latentspace/core/research/fetch_result.dart';
import 'package:latentspace/core/research/web_page_fetcher.dart';
import 'package:latentspace/core/research/web_search.dart';

import 'research_test_fakes.dart';

const _searchPage = '''
<!DOCTYPE html>
<html>
<body>
<div class="serp__results">
  <div class="result results_links results_links_deep web-result">
    <div class="links_main links_deep result__body">
      <h2 class="result__title">
        <a rel="nofollow" class="result__a"
           href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fexample.com%2Fpage%3Fq%3D1%26x%3D2&amp;rut=abc">
          Example Page
        </a>
      </h2>
      <a class="result__snippet" href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fexample.com%2Fpage">
        A <b>snippet</b> about the page.
      </a>
    </div>
  </div>
  <div class="result result--ad">
    <a class="result__a" href="https://ads.example/">Buy things</a>
    <a class="result__snippet">An advertisement.</a>
  </div>
  <div class="result results_links">
    <a class="result__a" href="https://direct.example/article">Direct result</a>
    <div class="result__snippet">No wrapper here.</div>
  </div>
  <div class="result results_links">
    <a class="result__a" href="//duckduckgo.com/l/?uddg=https%3A%2F%2Flocalhost%2Fhidden">Local target</a>
    <div class="result__snippet">Still a plain result.</div>
  </div>
  <div class="result results_links">
    <a class="result__a">Missing href</a>
  </div>
  <div class="result results_links">
    <a class="result__a" href="javascript:alert(1)">Script link</a>
  </div>
  <div class="result results_links">
    <a class="result__a" href="//duckduckgo.com/l/?rut=missing-target">No target</a>
  </div>
  <div class="result results_links">
    <a class="result__a" href="https://empty-title.example/">   </a>
  </div>
</div>
</body>
</html>
''';

void main() {
  WebPageFetcher buildFetcher(
    FakeResearchHttpClient client, {
    FakeHostResolver? resolver,
  }) {
    return WebPageFetcher(
      client: client,
      hostResolver:
          resolver ??
          FakeHostResolver({
            'html.duckduckgo.com': [publicAddress],
          }),
    );
  }

  DuckDuckGoHtmlSearchProvider buildProvider(
    FakeResearchHttpClient client, {
    int maxResults = 10,
    FakeHostResolver? resolver,
  }) {
    return DuckDuckGoHtmlSearchProvider(
      fetcher: buildFetcher(client, resolver: resolver),
      maxResults: maxResults,
    );
  }

  group('search request', () {
    test('queries the DuckDuckGo HTML endpoint', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async => textResponse(_searchPage),
      );

      await buildProvider(client).search('dart language');

      expect(
        client.requests.single.uri,
        Uri.https('html.duckduckgo.com', '/html/', {'q': 'dart language'}),
      );
    });

    test('returns no results for a blank query without a request', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async => textResponse(_searchPage),
      );

      final results = await buildProvider(client).search('   ');

      expect(results, isEmpty);
      expect(client.requests, isEmpty);
    });
  });

  group('parsing', () {
    test('normalizes result titles, unwrapped URLs and snippets', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async => textResponse(_searchPage),
      );

      final results = await buildProvider(client).search('example');

      expect(results.map((r) => r.title), [
        'Example Page',
        'Direct result',
        'Local target',
      ]);
      expect(results.map((r) => r.url), [
        Uri.parse('https://example.com/page?q=1&x=2'),
        Uri.parse('https://direct.example/article'),
        Uri.parse('https://localhost/hidden'),
      ]);
      expect(results[0].snippet, 'A snippet about the page.');
      expect(results[1].snippet, 'No wrapper here.');
    });

    test('drops malformed and advertisement entries', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async => textResponse(_searchPage),
      );

      final results = await buildProvider(client).search('example');

      final titles = results.map((r) => r.title);
      expect(titles, isNot(contains('Buy things')));
      expect(titles, isNot(contains('Missing href')));
      expect(titles, isNot(contains('Script link')));
      expect(titles, isNot(contains('No target')));
      expect(titles, isNot(contains('')));
    });

    test('keeps a result with an empty snippet', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async => textResponse(
          '<div class="result"><a class="result__a" href="https://example.com/">Only title</a></div>',
        ),
      );

      final results = await buildProvider(client).search('example');

      expect(results.single.title, 'Only title');
      expect(results.single.snippet, isEmpty);
    });

    test('the default result cap matches the tool maximum', () {
      final provider = DuckDuckGoHtmlSearchProvider(
        fetcher: buildFetcher(
          FakeResearchHttpClient(
            (uri, headers) async => textResponse(_searchPage),
          ),
        ),
      );

      expect(provider.maxResults, ResearchToolSupport.maxResultLimit);
    });

    test('honors maxResults', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async => textResponse(_searchPage),
      );

      final results = await buildProvider(
        client,
        maxResults: 2,
      ).search('example');

      expect(results, hasLength(2));
      expect(results.last.title, 'Direct result');
    });

    test('returns an empty list when the page has no results', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async =>
            textResponse('<html><body>No results</body></html>'),
      );

      expect(await buildProvider(client).search('nothing'), isEmpty);
    });
  });

  group('failures', () {
    test('maps an HTTP error to a typed safe error', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async => textResponse('bad gateway', statusCode: 502),
      );

      await expectLater(
        buildProvider(client).search('example'),
        throwsA(
          isA<FetchException>()
              .having((e) => e.kind, 'kind', FetchFailureKind.httpErrorStatus)
              .having((e) => e.statusCode, 'statusCode', 502)
              .having(
                (e) => e.message,
                'message',
                isNot(contains('duckduckgo')),
              ),
        ),
      );
    });

    test('maps a blocked address without leaking the host', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async => textResponse(_searchPage),
      );
      final resolver = FakeHostResolver({
        'html.duckduckgo.com': ['127.0.0.1'],
      });

      await expectLater(
        buildProvider(client, resolver: resolver).search('example'),
        throwsA(
          isA<FetchException>()
              .having((e) => e.kind, 'kind', FetchFailureKind.blockedAddress)
              .having(
                (e) => e.message,
                'message',
                isNot(contains('duckduckgo')),
              ),
        ),
      );
    });

    test('maps a transport failure to a typed safe error', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async =>
            throw Exception('socket failed for 93.184.216.34'),
      );

      await expectLater(
        buildProvider(client).search('example'),
        throwsA(
          isA<FetchException>()
              .having((e) => e.kind, 'kind', FetchFailureKind.networkFailure)
              .having(
                (e) => e.message,
                'message',
                isNot(contains('93.184.216.34')),
              )
              .having((e) => e.message, 'message', isNot(contains('socket'))),
        ),
      );
    });
  });
}
