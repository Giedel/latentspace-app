import 'research_source.dart';
import 'web_search.dart';

/// Bounded outcome of one research search.
///
/// [sources] has one record per entry of [results], in the same order. A
/// search source keeps the query, title, URL, snippet and search time but has
/// no content until the page is read.
class ResearchSearchReport {
  const ResearchSearchReport({
    required this.query,
    required this.results,
    required this.sources,
  });

  final String query;
  final List<WebSearchResult> results;
  final List<ResearchSourceRecord> sources;
}

/// One entry point to web research for the agent tools.
///
/// It composes the search provider and the source reader, so tools never open
/// a socket or parse HTML themselves. Failures surface as the typed safe
/// errors of the fetch layer.
class ResearchService {
  ResearchService(
    this._searchProvider,
    this._sourceReader, {
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final WebSearchProvider _searchProvider;
  final ResearchSourceReader _sourceReader;
  final DateTime Function() _clock;

  /// Searches the web for [query] and returns at most [limit] results.
  ///
  /// The provider contract has no per-call limit, so the bound is applied
  /// here after the provider returned its ordered results.
  Future<ResearchSearchReport> search(String query, {int? limit}) async {
    if (limit != null && limit < 1) {
      throw ArgumentError.value(limit, 'limit', 'Must be positive');
    }
    final trimmed = query.trim();
    final results = await _searchProvider.search(trimmed);
    final bounded = limit == null
        ? results
        : results.take(limit).toList(growable: false);
    final fetchedAt = _clock().toUtc();
    final sources = [
      for (final result in bounded)
        ResearchSourceRecord(
          query: trimmed,
          title: result.title,
          requestedUrl: result.url,
          finalUrl: result.url,
          snippet: result.snippet,
          fetchedAt: fetchedAt,
          truncated: false,
          content: '',
        ),
    ];
    return ResearchSearchReport(
      query: trimmed,
      results: bounded,
      sources: sources,
    );
  }

  /// Fetches [url] and returns its extracted text as a source record.
  Future<ResearchSourceRecord> read({
    required String query,
    required Uri url,
    String title = '',
    String snippet = '',
  }) {
    return _sourceReader.read(
      query: query,
      url: url,
      title: title,
      snippet: snippet,
    );
  }
}
