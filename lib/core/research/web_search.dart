import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import 'web_page_fetcher.dart';

/// One normalized web search result.
class WebSearchResult {
  const WebSearchResult({
    required this.title,
    required this.url,
    required this.snippet,
  });

  final String title;
  final Uri url;
  final String snippet;
}

/// Provider-neutral web search contract.
///
/// Implementations return normalized [WebSearchResult]s in the provider's
/// order. Failures surface as the typed safe errors of the fetch layer.
abstract interface class WebSearchProvider {
  Future<List<WebSearchResult>> search(String query);
}

/// Key-free [WebSearchProvider] backed by the DuckDuckGo HTML endpoint.
///
/// The endpoint needs no API key or account. It is reached through the
/// SSRF-safe [WebPageFetcher], so every hop is checked and failures stay
/// typed. Result links are unwrapped from DuckDuckGo's redirect form and
/// malformed entries are dropped.
class DuckDuckGoHtmlSearchProvider implements WebSearchProvider {
  const DuckDuckGoHtmlSearchProvider({
    required this.fetcher,
    this.maxResults = 10,
    this.requestHeaders = const {},
  }) : assert(maxResults > 0);

  static const _host = 'html.duckduckgo.com';

  /// Fetches the result page; injected so tests stay offline.
  final WebPageFetcher fetcher;

  /// Upper bound for returned results.
  final int maxResults;

  /// Extra headers for the search request.
  final Map<String, String> requestHeaders;

  @override
  Future<List<WebSearchResult>> search(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return const [];
    }
    final page = await fetcher.fetch(
      Uri.https(_host, '/html/', {'q': trimmed}),
      headers: requestHeaders,
    );
    return _parse(page.text);
  }

  List<WebSearchResult> _parse(String html) {
    final Document document;
    try {
      document = html_parser.parse(html);
    } catch (_) {
      return const [];
    }

    final results = <WebSearchResult>[];
    for (final element in document.querySelectorAll('.result')) {
      if (element.classes.contains('result--ad')) {
        continue;
      }
      final link = element.querySelector('a.result__a');
      if (link == null) {
        continue;
      }
      final title = _normalize(link.text);
      if (title.isEmpty) {
        continue;
      }
      final url = _resultUrl(link.attributes['href'] ?? '');
      if (url == null) {
        continue;
      }
      results.add(
        WebSearchResult(
          title: title,
          url: url,
          snippet: _normalize(
            element.querySelector('.result__snippet')?.text ?? '',
          ),
        ),
      );
      if (results.length >= maxResults) {
        break;
      }
    }
    return results;
  }

  /// Unwraps DuckDuckGo redirect links and accepts only http(s) targets.
  Uri? _resultUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    var parsed = Uri.tryParse(trimmed);
    if (parsed == null) {
      return null;
    }
    if (!parsed.hasScheme && trimmed.startsWith('//')) {
      parsed = Uri.tryParse('https:$trimmed');
      if (parsed == null) {
        return null;
      }
    }
    final host = parsed.host.toLowerCase();
    final isDuckDuckGo =
        host == 'duckduckgo.com' || host.endsWith('.duckduckgo.com');
    if (parsed.path == '/l/' && (host.isEmpty || isDuckDuckGo)) {
      final target = parsed.queryParameters['uddg'];
      if (target == null || target.trim().isEmpty) {
        return null;
      }
      parsed = Uri.tryParse(target);
      if (parsed == null) {
        return null;
      }
    }
    final scheme = parsed.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') {
      return null;
    }
    if (parsed.host.isEmpty) {
      return null;
    }
    return parsed;
  }

  static String _normalize(String raw) =>
      raw.replaceAll(RegExp(r'[\s\u00A0]+'), ' ').trim();
}
