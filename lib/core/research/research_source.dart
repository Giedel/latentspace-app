import 'html_content_extractor.dart';
import 'web_page_fetcher.dart';

/// Immutable record of one retrieved research source.
///
/// It keeps where the source came from, what was asked for, where the fetch
/// ended after redirects and when it happened, so an answer can be traced
/// back to its sources.
class ResearchSourceRecord {
  const ResearchSourceRecord({
    required this.query,
    required this.title,
    required this.requestedUrl,
    required this.finalUrl,
    required this.snippet,
    required this.fetchedAt,
    required this.truncated,
    required this.content,
  });

  /// Search query or user intent that led to this source.
  final String query;

  /// Search result title, or the page title when none was given.
  final String title;

  /// URL that was requested, before redirects.
  final Uri requestedUrl;

  /// URL of the final response, after redirects.
  final Uri finalUrl;

  /// Search result snippet, empty when the source did not come from search.
  final String snippet;

  /// When the page was fetched, in UTC.
  final DateTime fetchedAt;

  /// Whether the content was cut by the fetch size cap or the extractor.
  final bool truncated;

  /// Extracted main text of the page.
  final String content;
}

/// Fetches a page and turns it into a [ResearchSourceRecord].
///
/// The fetcher enforces the SSRF and resource guards, so failures surface as
/// the typed safe errors of the fetch layer and never leak host or socket
/// details.
class ResearchSourceReader {
  ResearchSourceReader({
    required this.fetcher,
    this.extractor = const HtmlContentExtractor(),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final WebPageFetcher fetcher;
  final HtmlContentExtractor extractor;
  final DateTime Function() _clock;

  /// Fetches [url] for [query] and records the extracted source.
  ///
  /// [title] and [snippet] normally come from a search result; without a
  /// title the page's own title is used.
  Future<ResearchSourceRecord> read({
    required String query,
    required Uri url,
    String title = '',
    String snippet = '',
  }) async {
    final page = await fetcher.fetch(url);
    final extracted = extractor.extract(page.text);
    final searchTitle = title.trim();
    return ResearchSourceRecord(
      query: query,
      title: searchTitle.isNotEmpty ? searchTitle : extracted.title,
      requestedUrl: url,
      finalUrl: page.finalUri,
      snippet: snippet,
      fetchedAt: _clock().toUtc(),
      truncated: page.truncated || extracted.truncated,
      content: extracted.text,
    );
  }
}
