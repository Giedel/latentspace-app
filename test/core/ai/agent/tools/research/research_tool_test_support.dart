import 'package:latentspace/core/research/research_service.dart';
import 'package:latentspace/core/research/research_source.dart';
import 'package:latentspace/core/research/web_search.dart';

/// In-memory [ResearchService]; no provider, socket or page is ever touched.
class FakeResearchService implements ResearchService {
  FakeResearchService({
    this.report,
    this.record,
    this.searchFailure,
    this.readFailure,
  });

  ResearchSearchReport? report;
  ResearchSourceRecord? record;
  Object? searchFailure;
  Object? readFailure;

  final List<String> searchQueries = [];
  final List<int?> searchLimits = [];
  final List<({String query, Uri url, String title, String snippet})>
  readRequests = [];

  int searchCalls = 0;
  int readCalls = 0;

  @override
  Future<ResearchSearchReport> search(String query, {int? limit}) async {
    searchCalls++;
    searchQueries.add(query);
    searchLimits.add(limit);
    final failure = searchFailure;
    if (failure != null) {
      throw failure;
    }
    return report ??
        ResearchSearchReport(
          query: query,
          results: const [],
          sources: const [],
        );
  }

  @override
  Future<ResearchSourceRecord> read({
    required String query,
    required Uri url,
    String title = '',
    String snippet = '',
  }) async {
    readCalls++;
    readRequests.add((query: query, url: url, title: title, snippet: snippet));
    final failure = readFailure;
    if (failure != null) {
      throw failure;
    }
    return record ?? sampleRecord(query: query, requestedUrl: url);
  }
}

WebSearchResult searchResult(String title, String url, {String snippet = ''}) =>
    WebSearchResult(title: title, url: Uri.parse(url), snippet: snippet);

ResearchSourceRecord sampleRecord({
  String query = 'dart',
  String title = 'Page Title',
  Uri? requestedUrl,
  Uri? finalUrl,
  String snippet = '',
  DateTime? fetchedAt,
  bool truncated = false,
  String content = 'Useful content.',
}) {
  final url = Uri.parse('https://example.com/page');
  return ResearchSourceRecord(
    query: query,
    title: title,
    requestedUrl: requestedUrl ?? url,
    finalUrl: finalUrl ?? requestedUrl ?? url,
    snippet: snippet,
    fetchedAt: fetchedAt ?? DateTime.utc(2026, 12, 23, 5, 7, 9),
    truncated: truncated,
    content: content,
  );
}

ResearchSearchReport sampleReport({
  String query = 'dart',
  List<WebSearchResult>? results,
}) {
  final hits =
      results ??
      [
        searchResult('First', 'https://example.com/one', snippet: 'One.'),
        searchResult('Second', 'https://example.com/two', snippet: 'Two.'),
      ];
  return ResearchSearchReport(
    query: query,
    results: hits,
    sources: [
      for (final hit in hits)
        ResearchSourceRecord(
          query: query,
          title: hit.title,
          requestedUrl: hit.url,
          finalUrl: hit.url,
          snippet: hit.snippet,
          fetchedAt: DateTime.utc(2026, 12, 23, 5, 7, 9),
          truncated: false,
          content: '',
        ),
    ],
  );
}
