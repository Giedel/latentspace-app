import 'dart:async';

import 'package:http/http.dart' as http;

/// One HTTP response delivered by [ResearchHttpClient].
///
/// The body stays a byte stream so the fetch service can enforce its size cap
/// while reading and can cancel an unwanted response early.
class ResearchHttpResponse {
  ResearchHttpResponse({
    required this.statusCode,
    required Map<String, String> headers,
    required this.body,
  }) : headers = Map.unmodifiable(headers);

  final int statusCode;
  final Map<String, String> headers;
  final Stream<List<int>> body;
}

/// Minimal HTTP contract for network research.
///
/// Implementations must not follow redirects automatically: the fetch service
/// revalidates every hop.
abstract interface class ResearchHttpClient {
  Future<ResearchHttpResponse> get(
    Uri uri, {
    Map<String, String> headers = const {},
  });
}

/// [ResearchHttpClient] backed by `package:http`.
class PackageHttpResearchClient implements ResearchHttpClient {
  PackageHttpResearchClient({http.Client? client})
    : _client = client ?? http.Client(),
      _ownsClient = client == null;

  final http.Client _client;
  final bool _ownsClient;

  @override
  Future<ResearchHttpResponse> get(
    Uri uri, {
    Map<String, String> headers = const {},
  }) async {
    final request = http.Request('GET', uri)
      ..followRedirects = false
      ..headers.addAll(headers);
    final response = await _client.send(request);
    return ResearchHttpResponse(
      statusCode: response.statusCode,
      headers: response.headers,
      body: response.stream,
    );
  }

  /// Closes the underlying client when this adapter created it.
  void close() {
    if (_ownsClient) {
      _client.close();
    }
  }
}
