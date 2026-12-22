import 'dart:convert';
import 'dart:io';

import 'package:latentspace/core/research/host_resolver.dart';
import 'package:latentspace/core/research/research_http_client.dart';
import 'package:latentspace/core/research/web_search.dart';

/// One HTTP request recorded by [FakeResearchHttpClient].
class RecordedRequest {
  RecordedRequest(this.uri, Map<String, String> headers)
    : headers = Map.unmodifiable(headers);

  final Uri uri;
  final Map<String, String> headers;

  /// Case-insensitive header lookup.
  String? header(String name) {
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == name.toLowerCase()) {
        return entry.value;
      }
    }
    return null;
  }
}

typedef FakeHttpHandler =
    Future<ResearchHttpResponse> Function(
      Uri uri,
      Map<String, String> headers,
    );

/// In-memory [ResearchHttpClient]; no socket is ever opened.
class FakeResearchHttpClient implements ResearchHttpClient {
  FakeResearchHttpClient(this._handler);

  final FakeHttpHandler _handler;
  final List<RecordedRequest> requests = [];

  @override
  Future<ResearchHttpResponse> get(
    Uri uri, {
    Map<String, String> headers = const {},
  }) {
    requests.add(RecordedRequest(uri, headers));
    return _handler(uri, headers);
  }
}

/// In-memory [HostResolver]; no DNS lookup is ever performed.
class FakeHostResolver implements HostResolver {
  FakeHostResolver([Map<String, List<String>> addresses = const {}])
    : _addresses = addresses;

  final Map<String, List<String>> _addresses;
  final List<String> lookups = [];

  @override
  Future<List<InternetAddress>> resolve(String host) async {
    lookups.add(host);
    final addresses = _addresses[host];
    if (addresses == null) {
      throw Exception('FakeHostResolver has no entry for $host');
    }
    return addresses.map(InternetAddress.new).toList();
  }
}

/// In-memory [WebSearchProvider]; no HTTP request is ever made.
class FakeWebSearchProvider implements WebSearchProvider {
  FakeWebSearchProvider({this.results = const [], this.failure});

  final List<WebSearchResult> results;
  final Object? failure;
  final List<String> queries = [];

  @override
  Future<List<WebSearchResult>> search(String query) async {
    queries.add(query);
    final failure = this.failure;
    if (failure != null) {
      throw failure;
    }
    return results;
  }
}

/// A clearly public unicast address used for allowed hosts.
const publicAddress = '93.184.216.34';

/// A second public address for redirect targets.
const otherPublicAddress = '93.184.216.35';

ResearchHttpResponse textResponse(
  String body, {
  int statusCode = 200,
  Map<String, String> headers = const {
    'content-type': 'text/html; charset=utf-8',
  },
}) {
  return ResearchHttpResponse(
    statusCode: statusCode,
    headers: headers,
    body: Stream.value(utf8.encode(body)),
  );
}

ResearchHttpResponse bytesResponse(
  List<int> bytes, {
  int statusCode = 200,
  Map<String, String> headers = const {},
}) {
  return ResearchHttpResponse(
    statusCode: statusCode,
    headers: headers,
    body: Stream.value(bytes),
  );
}

ResearchHttpResponse redirectResponse(
  String location, {
  int statusCode = 302,
}) {
  return ResearchHttpResponse(
    statusCode: statusCode,
    headers: {'location': location},
    body: const Stream.empty(),
  );
}
