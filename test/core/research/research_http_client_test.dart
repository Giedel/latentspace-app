import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:latentspace/core/research/research_http_client.dart';

class _RecordingHttpClient extends http.BaseClient {
  _RecordingHttpClient(this._onSend);

  final http.StreamedResponse Function(http.BaseRequest request) _onSend;
  final List<http.BaseRequest> requests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request);
    return _onSend(request);
  }
}

void main() {
  test(
    'sends one GET without automatic redirects and maps the response',
    () async {
      final recording = _RecordingHttpClient(
        (request) => http.StreamedResponse(
          Stream.value(utf8.encode('hello')),
          201,
          headers: {'content-type': 'text/plain'},
        ),
      );
      final client = PackageHttpResearchClient(client: recording);

      final response = await client.get(
        Uri.parse('https://example.com/page'),
        headers: {'authorization': 'Bearer token'},
      );

      final request = recording.requests.single;
      expect(request.method, 'GET');
      expect(request.url, Uri.parse('https://example.com/page'));
      expect(request.followRedirects, isFalse);
      expect(request.headers['authorization'], 'Bearer token');

      expect(response.statusCode, 201);
      expect(response.headers['content-type'], 'text/plain');
      expect(await response.body.transform(utf8.decoder).join(), 'hello');
    },
  );

  test('returns unmodifiable headers', () {
    final response = ResearchHttpResponse(
      statusCode: 200,
      headers: {'content-type': 'text/html'},
      body: const Stream.empty(),
    );

    expect(() => response.headers['x'] = 'y', throwsUnsupportedError);
  });

  test('does not close an injected http client', () async {
    final recording = _RecordingHttpClient(
      (request) => http.StreamedResponse(const Stream.empty(), 204),
    );
    final client = PackageHttpResearchClient(client: recording);

    client.close();

    final response = await client.get(Uri.parse('https://example.com/'));
    expect(response.statusCode, 204);
  });
}
