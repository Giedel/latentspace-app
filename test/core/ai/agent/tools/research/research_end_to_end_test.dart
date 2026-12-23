import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/research/research_tool_support.dart';
import 'package:latentspace/core/ai/agent/tools/research/research_tools.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';
import 'package:latentspace/core/ai/agent/tools/tool_executor.dart';
import 'package:latentspace/core/ai/agent/tools/tool_registry_factory.dart';
import 'package:latentspace/core/research/html_content_extractor.dart';
import 'package:latentspace/core/research/research_service.dart';
import 'package:latentspace/core/research/research_source.dart';
import 'package:latentspace/core/research/web_page_fetcher.dart';
import 'package:latentspace/core/research/web_search.dart';

import '../../../../research/research_test_fakes.dart';

/// A DuckDuckGo HTML result page with one wrapped result and one direct one.
const _searchPage = '''
<!DOCTYPE html>
<html>
<body>
<div class="serp__results">
  <div class="result results_links">
    <a rel="nofollow" class="result__a"
       href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fexample.com%2Farticle%3Fid%3D7">
      Example Article
    </a>
    <a class="result__snippet">A <b>useful</b> snippet.</a>
  </div>
  <div class="result results_links">
    <a class="result__a" href="https://direct.example/page">Direct Result</a>
    <div class="result__snippet">Direct snippet.</div>
  </div>
  <div class="result result--ad">
    <a class="result__a" href="https://ads.example/">Buy things</a>
  </div>
</div>
</body>
</html>
''';

const _articlePage = '''
<!DOCTYPE html>
<html>
<head><title>Article Title</title></head>
<body>
  <nav>Site navigation</nav>
  <article>
    <h1>Article Title</h1>
    <p>Useful article body.</p>
  </article>
</body>
</html>
''';

/// The complete research stack over fake HTTP and fake DNS only.
class _ResearchStack {
  _ResearchStack({
    required this.client,
    required this.resolver,
    required this.executor,
  });

  final FakeResearchHttpClient client;
  final FakeHostResolver resolver;
  final ToolExecutor executor;

  Future<ToolResult> run(
    String toolName,
    Map<String, Object?> arguments, {
    String approvalState = ApprovalState.approved,
  }) {
    return executor.execute(
      toolName: toolName,
      arguments: arguments,
      context: const ToolContext(),
      approvalState: approvalState,
    );
  }
}

void main() {
  final now = DateTime.utc(2026, 12, 23, 8, 30);

  _ResearchStack buildStack({
    required FakeHttpHandler handler,
    Map<String, List<String>> addresses = const {},
  }) {
    final client = FakeResearchHttpClient(handler);
    final resolver = FakeHostResolver({
      'html.duckduckgo.com': [publicAddress],
      'example.com': [publicAddress],
      ...addresses,
    });
    final fetcher = WebPageFetcher(client: client, hostResolver: resolver);
    final service = ResearchService(
      DuckDuckGoHtmlSearchProvider(fetcher: fetcher),
      ResearchSourceReader(
        fetcher: fetcher,
        extractor: const HtmlContentExtractor(),
        clock: () => now,
      ),
      clock: () => now,
    );
    return _ResearchStack(
      client: client,
      resolver: resolver,
      executor: ToolExecutor(
        registry: createAgentToolRegistry(
          domainTools: createResearchTools(service),
        ),
      ),
    );
  }

  group('web_search end to end', () {
    test(
      'returns results with URLs and source records when approved',
      () async {
        final stack = buildStack(
          handler: (uri, headers) async => textResponse(_searchPage),
        );

        final result = await stack.run('web_search', {'query': 'example'});

        expect(
          stack.client.requests.single.uri,
          Uri.https('html.duckduckgo.com', '/html/', {'q': 'example'}),
        );
        expect(stack.resolver.lookups, ['html.duckduckgo.com']);
        expect(result.data['query'], 'example');
        expect(result.data['count'], 2);
        final results = (result.data['results'] as List).cast<Map>();
        expect(results.map((entry) => entry['title']), [
          'Example Article',
          'Direct Result',
        ]);
        expect(results.map((entry) => entry['url']), [
          'https://example.com/article?id=7',
          'https://direct.example/page',
        ]);
        expect(results.first['snippet'], 'A useful snippet.');
        final sources = (result.data['sources'] as List).cast<Map>();
        expect(sources, hasLength(2));
        expect(sources.first['query'], 'example');
        expect(sources.first['title'], 'Example Article');
        expect(
          sources.first['requested_url'],
          'https://example.com/article?id=7',
        );
        expect(sources.first['final_url'], 'https://example.com/article?id=7');
        expect(sources.first['snippet'], 'A useful snippet.');
        expect(sources.first['fetched_at'], '2026-12-23T08:30:00.000Z');
        expect(sources.first['truncated'], isFalse);
        expect(sources.last['requested_url'], 'https://direct.example/page');
        expect(result.data['untrusted_content_notice'], isNotEmpty);
      },
    );

    test('drops advertisements and unwraps redirect links', () async {
      final stack = buildStack(
        handler: (uri, headers) async => textResponse(_searchPage),
      );

      final result = await stack.run('web_search', {'query': 'example'});

      final urls = ((result.data['results'] as List).cast<Map>()).map(
        (entry) => entry['url'],
      );
      expect(urls, isNot(contains('https://ads.example/')));
      expect(urls, isNot(contains(startsWith('https://duckduckgo.com'))));
    });
  });

  group('read_webpage end to end', () {
    test(
      'follows a redirect and wraps the text with its source record',
      () async {
        final stack = buildStack(
          handler: (uri, headers) async {
            if (uri.path == '/start') {
              return redirectResponse('https://example.com/final');
            }
            return textResponse(_articlePage);
          },
        );

        final result = await stack.run('read_webpage', {
          'url': 'https://example.com/start',
          'query': 'example',
        });

        expect(stack.client.requests.map((request) => request.uri), [
          Uri.parse('https://example.com/start'),
          Uri.parse('https://example.com/final'),
        ]);
        expect(result.data['query'], 'example');
        expect(result.data['title'], 'Article Title');
        expect(result.data['requested_url'], 'https://example.com/start');
        expect(result.data['final_url'], 'https://example.com/final');
        expect(result.data['fetched_at'], '2026-12-23T08:30:00.000Z');
        expect(result.data['truncated'], isFalse);
        final content = result.data['content'] as String;
        expect(content, startsWith(ResearchToolSupport.untrustedContentBegin));
        expect(content, endsWith(ResearchToolSupport.untrustedContentEnd));
        expect(content, contains('Useful article body.'));
        expect(content, isNot(contains('Site navigation')));
        expect(result.data['untrusted_content_notice'], isNotEmpty);
      },
    );
  });

  group('permission boundary', () {
    test('a denied search never fetches', () async {
      final stack = buildStack(
        handler: (uri, headers) async => textResponse(_searchPage),
      );

      await expectLater(
        stack.run('web_search', {
          'query': 'example',
        }, approvalState: ApprovalState.denied),
        throwsA(isA<ToolPermissionException>()),
      );
      expect(stack.client.requests, isEmpty);
      expect(stack.resolver.lookups, isEmpty);
    });

    test('a denied page read never fetches', () async {
      final stack = buildStack(
        handler: (uri, headers) async => textResponse(_articlePage),
      );

      await expectLater(
        stack.run('read_webpage', {
          'url': 'https://example.com/page',
        }, approvalState: ApprovalState.denied),
        throwsA(isA<ToolPermissionException>()),
      );
      expect(stack.client.requests, isEmpty);
      expect(stack.resolver.lookups, isEmpty);
    });

    test('an unapproved external call never fetches', () async {
      final stack = buildStack(
        handler: (uri, headers) async => textResponse(_searchPage),
      );

      await expectLater(
        stack.run('web_search', {
          'query': 'example',
        }, approvalState: ApprovalState.notRequired),
        throwsA(isA<ToolPermissionException>()),
      );
      expect(stack.client.requests, isEmpty);
    });
  });

  group('address boundary', () {
    test('a redirect to a private address fails safely', () async {
      final stack = buildStack(
        handler: (uri, headers) async =>
            redirectResponse('http://internal.example/secret'),
        addresses: {
          'internal.example': ['10.0.0.5'],
        },
      );

      try {
        await stack.run('read_webpage', {'url': 'https://example.com/start'});
        fail('expected a tool error');
      } on ToolException catch (error) {
        expect(error, isA<ToolExecutionException>());
        expect(error.message, 'The address is not allowed.');
        expect(error.message, isNot(contains('internal.example')));
        expect(error.message, isNot(contains('10.0.0.5')));
        expect(error.message, isNot(contains('example.com')));
      }
      expect(
        stack.client.requests.single.uri,
        Uri.parse('https://example.com/start'),
      );
      expect(stack.resolver.lookups, contains('internal.example'));
    });

    test('a redirect to loopback fails safely', () async {
      final stack = buildStack(
        handler: (uri, headers) async =>
            redirectResponse('http://127.0.0.1:8080/admin'),
      );

      try {
        await stack.run('read_webpage', {'url': 'https://example.com/start'});
        fail('expected a tool error');
      } on ToolException catch (error) {
        expect(error.message, 'The address is not allowed.');
        expect(error.message, isNot(contains('127.0.0.1')));
      }
      expect(stack.client.requests, hasLength(1));
    });
  });
}
