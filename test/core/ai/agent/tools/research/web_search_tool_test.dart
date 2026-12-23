import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/research/research_tool_support.dart';
import 'package:latentspace/core/ai/agent/tools/research/web_search_tool.dart';
import 'package:latentspace/core/ai/agent/tools/tool_cancellation.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';
import 'package:latentspace/core/ai/agent/tools/tool_executor.dart';
import 'package:latentspace/core/ai/agent/tools/tool_registry_factory.dart';
import 'package:latentspace/core/ai/agent/tools/tool_reversibility.dart';
import 'package:latentspace/core/research/fetch_result.dart';

import 'research_tool_test_support.dart';

void main() {
  late FakeResearchService service;
  late WebSearchTool tool;

  setUp(() {
    service = FakeResearchService();
    tool = WebSearchTool(service);
  });

  ToolExecutor executor() =>
      ToolExecutor(registry: createAgentToolRegistry(domainTools: [tool]));

  Future<ToolResult> run(
    Map<String, Object?> arguments, {
    String approvalState = ApprovalState.approved,
    ToolContext context = const ToolContext(),
  }) {
    return executor().execute(
      toolName: 'web_search',
      arguments: arguments,
      context: context,
      approvalState: approvalState,
    );
  }

  group('metadata', () {
    test('is an external, no-side-effect research tool', () {
      expect(tool.name, 'web_search');
      expect(tool.risk, ToolRisk.external);
      expect(tool.reversibility, ToolReversibility.noSideEffects);
      expect(tool.description, isNotEmpty);
      expect(tool.availability.requiredCapabilities, isEmpty);
    });

    test('declares a closed bounded schema', () {
      final schema = tool.parameterSchema;
      final properties = (schema['properties'] as Map).cast<String, Object?>();

      expect(schema['type'], 'object');
      expect(schema['additionalProperties'], isFalse);
      expect(schema['required'], ['query']);
      expect(properties.keys, ['query', 'limit']);
      final query = (properties['query'] as Map).cast<String, Object?>();
      expect(query['type'], 'string');
      expect(query['minLength'], 1);
      expect(query['maxLength'], ResearchToolSupport.maxQueryLength);
      final limit = (properties['limit'] as Map).cast<String, Object?>();
      expect(limit['type'], 'integer');
      expect(limit['minimum'], 1);
      expect(limit['maximum'], ResearchToolSupport.maxResultLimit);
    });
  });

  group('output', () {
    test('returns normalized results with their source records', () async {
      service.report = sampleReport();

      final result = await run({'query': 'dart'});

      expect(result.data['query'], 'dart');
      expect(result.data['count'], 2);
      final results = (result.data['results'] as List).cast<Map>();
      expect(results.map((r) => r['title']), ['First', 'Second']);
      expect(results.map((r) => r['url']), [
        'https://example.com/one',
        'https://example.com/two',
      ]);
      expect(results.map((r) => r['snippet']), ['One.', 'Two.']);
      final sources = (result.data['sources'] as List).cast<Map>();
      expect(sources, hasLength(2));
      expect(sources.first['query'], 'dart');
      expect(sources.first['title'], 'First');
      expect(sources.first['requested_url'], 'https://example.com/one');
      expect(sources.first['final_url'], 'https://example.com/one');
      expect(sources.first['snippet'], 'One.');
      expect(sources.first['fetched_at'], '2026-12-23T05:07:09.000Z');
      expect(sources.first['truncated'], isFalse);
      expect(result.data['untrusted_content_notice'], isNotEmpty);
    });

    test('caps result titles and snippets', () async {
      service.report = sampleReport(
        results: [
          searchResult(
            't' * 400,
            'https://example.com/one',
            snippet: 's' * 900,
          ),
        ],
      );

      final result = await run({'query': 'dart'});

      final entry = ((result.data['results'] as List).single as Map);
      expect(
        (entry['title'] as String).length,
        ResearchToolSupport.maxResultTitleLength,
      );
      expect(
        (entry['snippet'] as String).length,
        ResearchToolSupport.maxSnippetLength,
      );
      final source = ((result.data['sources'] as List).single as Map);
      expect(
        (source['title'] as String).length,
        ResearchToolSupport.maxResultTitleLength,
      );
      expect(
        (source['snippet'] as String).length,
        ResearchToolSupport.maxSnippetLength,
      );
    });

    test('caps result URLs and sanitizes titles and snippets', () async {
      final longUrl = 'https://example.com/${'a' * 4000}';
      service.report = sampleReport(
        results: [
          searchResult('Ti\u0000tle', longUrl, snippet: 'Snip\u0007pet'),
        ],
      );

      final result = await run({'query': 'dart'});

      final entry = (result.data['results'] as List).single as Map;
      expect(
        (entry['url'] as String).length,
        ResearchToolSupport.maxUrlLength,
      );
      expect(entry['title'], 'Title');
      expect(entry['snippet'], 'Snippet');
      final source = (result.data['sources'] as List).single as Map;
      expect(
        (source['requested_url'] as String).length,
        ResearchToolSupport.maxUrlLength,
      );
      expect(source['title'], 'Title');
      expect(source['snippet'], 'Snippet');
    });

    test('caps the result count even if the service returns more', () async {
      service.report = sampleReport(
        results: [
          for (var i = 0; i < 5; i++)
            searchResult('Result $i', 'https://example.com/$i'),
        ],
      );

      final result = await run({'query': 'dart', 'limit': 2});

      expect(result.data['count'], 2);
      expect(result.data['results'], hasLength(2));
      expect(result.data['sources'], hasLength(2));
    });

    test('returns an empty bounded result when nothing was found', () async {
      final result = await run({'query': 'nothing'});

      expect(result.data['results'], isEmpty);
      expect(result.data['sources'], isEmpty);
      expect(result.data['count'], 0);
    });
  });

  group('arguments', () {
    test('passes the query and the default limit to the service', () async {
      await run({'query': '  dart  '});

      expect(service.searchQueries, ['dart']);
      expect(service.searchLimits, [ResearchToolSupport.defaultResultLimit]);
    });

    test('passes an explicit limit to the service', () async {
      await run({'query': 'dart', 'limit': 3});

      expect(service.searchLimits, [3]);
    });

    test('rejects a blank query without searching', () async {
      await expectLater(
        run({'query': '   '}),
        throwsA(isA<ToolValidationException>()),
      );
      expect(service.searchCalls, 0);
    });

    test('rejects a missing query', () async {
      await expectLater(run(const {}), throwsA(isA<ToolValidationException>()));
      expect(service.searchCalls, 0);
    });

    test('rejects an over-long query', () async {
      await expectLater(
        run({'query': 'q' * (ResearchToolSupport.maxQueryLength + 1)}),
        throwsA(isA<ToolValidationException>()),
      );
      expect(service.searchCalls, 0);
    });

    test('rejects a limit outside the bounds', () async {
      for (final limit in [0, -1, ResearchToolSupport.maxResultLimit + 1]) {
        await expectLater(
          run({'query': 'dart', 'limit': limit}),
          throwsA(isA<ToolValidationException>()),
          reason: '$limit',
        );
      }
      expect(service.searchCalls, 0);
    });

    test('rejects unknown arguments', () async {
      await expectLater(
        run({'query': 'dart', 'url': 'https://example.com'}),
        throwsA(isA<ToolValidationException>()),
      );
      expect(service.searchCalls, 0);
    });
  });

  group('permissions', () {
    test('external risk requires explicit approval', () async {
      await expectLater(
        run({'query': 'dart'}, approvalState: ApprovalState.notRequired),
        throwsA(isA<ToolPermissionException>()),
      );
      expect(service.searchCalls, 0);
    });

    test('a denied call never searches', () async {
      await expectLater(
        run({'query': 'dart'}, approvalState: ApprovalState.denied),
        throwsA(isA<ToolPermissionException>()),
      );
      expect(service.searchCalls, 0);
    });

    test('an approved call searches', () async {
      await run({'query': 'dart'});

      expect(service.searchCalls, 1);
    });
  });

  group('cancellation', () {
    test('does not search when the task is already cancelled', () async {
      final cancellation = ToolCancellation()..cancel();

      await expectLater(
        tool.execute(ToolContext(cancellation: cancellation), {
          'query': 'dart',
        }),
        throwsA(isA<ToolCancelledException>()),
      );
      expect(service.searchCalls, 0);
    });

    test('does not search when the cancellation token is disposed', () async {
      final cancellation = ToolCancellation()..dispose();

      await expectLater(
        run({
          'query': 'dart',
        }, context: ToolContext(cancellation: cancellation)),
        throwsA(isA<ToolExecutionException>()),
      );
      expect(service.searchCalls, 0);
    });
  });

  group('errors', () {
    const expected = {
      FetchFailureKind.invalidUrl: 'The URL is not a valid http or https URL.',
      FetchFailureKind.blockedAddress: 'The address is not allowed.',
      FetchFailureKind.tooManyRedirects: 'Too many redirects.',
      FetchFailureKind.timeout: 'The request timed out.',
      FetchFailureKind.networkFailure: 'The network request failed.',
      FetchFailureKind.responseTooLarge: 'The response is too large.',
      FetchFailureKind.unsupportedContentType:
          'The response content type is not supported.',
      FetchFailureKind.httpErrorStatus: 'The server returned an error status.',
    };

    test('maps every fetch failure kind to a safe message', () async {
      for (final entry in expected.entries) {
        service.searchFailure = FetchException(entry.key, statusCode: 500);

        await expectLater(
          run({'query': 'dart'}),
          throwsA(
            isA<ToolException>().having(
              (error) => error.message,
              'message',
              entry.value,
            ),
          ),
          reason: entry.key.name,
        );
      }
    });

    test('never leaks the host, address or socket detail', () async {
      service.searchFailure = const FetchException(
        FetchFailureKind.blockedAddress,
      );

      try {
        await run({'query': 'dart'});
        fail('expected a tool error');
      } on ToolException catch (error) {
        expect(error.message, isNot(contains('example.com')));
        expect(error.message, isNot(contains('93.184')));
        expect(error.message, isNot(contains('Socket')));
      }
    });

    test('does not swallow unexpected errors', () async {
      service.searchFailure = StateError('boom');

      await expectLater(
        tool.execute(const ToolContext(), {'query': 'dart'}),
        throwsStateError,
      );
    });
  });
}
