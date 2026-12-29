import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/research/fetch_result.dart';
import 'package:latentspace/core/research/research_http_client.dart';
import 'package:latentspace/core/research/web_page_fetcher.dart';

import 'research_test_fakes.dart';

void main() {
  WebPageFetcher buildFetcher(
    FakeResearchHttpClient client,
    FakeHostResolver resolver, {
    Duration requestTimeout = const Duration(seconds: 5),
    int maxResponseBytes = 1024 * 1024,
    int maxRedirects = 5,
  }) {
    return WebPageFetcher(
      client: client,
      hostResolver: resolver,
      requestTimeout: requestTimeout,
      maxResponseBytes: maxResponseBytes,
      maxRedirects: maxRedirects,
    );
  }

  FakeHostResolver publicResolver([
    Map<String, List<String>> extra = const {},
  ]) {
    return FakeHostResolver({
      'example.com': [publicAddress],
      'other.example': [otherPublicAddress],
      ...extra,
    });
  }

  Future<FetchException> expectFailure(
    Future<FetchedPage> future,
    FetchFailureKind kind,
  ) async {
    try {
      await future;
    } on FetchException catch (error) {
      expect(error.kind, kind);
      return error;
    }
    fail('Expected a FetchException of kind $kind');
  }

  group('success', () {
    test('fetches a public HTML page and returns the decoded result', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async => textResponse('<html>Hello</html>'),
      );
      final fetcher = buildFetcher(client, publicResolver());

      final page = await fetcher.fetch(Uri.parse('https://example.com/page'));

      expect(page.finalUri, Uri.parse('https://example.com/page'));
      expect(page.statusCode, 200);
      expect(page.contentType, 'text/html');
      expect(page.text, '<html>Hello</html>');
      expect(page.truncated, isFalse);
      expect(client.requests.single.uri, Uri.parse('https://example.com/page'));
    });

    test('allows plain text, XHTML and JSON content types', () async {
      for (final contentType in [
        'text/plain',
        'application/xhtml+xml',
        'application/json',
      ]) {
        final client = FakeResearchHttpClient(
          (uri, headers) async =>
              textResponse('ok', headers: {'content-type': contentType}),
        );
        final fetcher = buildFetcher(client, publicResolver());

        final page = await fetcher.fetch(Uri.parse('https://example.com/'));

        expect(page.contentType, contentType);
        expect(page.text, 'ok');
      }
    });

    test('decodes the charset declared by the response', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async => bytesResponse(
          [0xE9],
          headers: {'content-type': 'text/plain; charset=iso-8859-1'},
        ),
      );
      final fetcher = buildFetcher(client, publicResolver());

      final page = await fetcher.fetch(Uri.parse('https://example.com/'));

      expect(page.text, 'é');
    });
  });

  group('redirects', () {
    test(
      'follows a relative and an absolute redirect within the limit',
      () async {
        final client = FakeResearchHttpClient((uri, headers) async {
          return switch (uri.path) {
            '/start' => redirectResponse('/middle'),
            '/middle' => redirectResponse('https://example.com/end'),
            _ => textResponse('done'),
          };
        });
        final fetcher = buildFetcher(client, publicResolver());

        final page = await fetcher.fetch(
          Uri.parse('https://example.com/start'),
        );

        expect(page.finalUri, Uri.parse('https://example.com/end'));
        expect(page.text, 'done');
        expect(client.requests.map((request) => request.uri.path), [
          '/start',
          '/middle',
          '/end',
        ]);
      },
    );

    test('fails after more than five redirects', () async {
      var hops = 0;
      final client = FakeResearchHttpClient((uri, headers) async {
        hops++;
        return redirectResponse('/hop$hops');
      });
      final fetcher = buildFetcher(client, publicResolver());

      await expectFailure(
        fetcher.fetch(Uri.parse('https://example.com/start')),
        FetchFailureKind.tooManyRedirects,
      );
      expect(client.requests, hasLength(6));
    });

    test('accepts exactly five redirects', () async {
      var hops = 0;
      final client = FakeResearchHttpClient((uri, headers) async {
        if (hops < 5) {
          hops++;
          return redirectResponse('/hop$hops');
        }
        return textResponse('done');
      });
      final fetcher = buildFetcher(client, publicResolver());

      final page = await fetcher.fetch(Uri.parse('https://example.com/start'));

      expect(page.text, 'done');
      expect(client.requests, hasLength(6));
    });

    test('blocks a redirect to a private address', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async =>
            redirectResponse('http://internal.example/secret'),
      );
      final resolver = publicResolver({
        'internal.example': ['10.0.0.5'],
      });
      final fetcher = buildFetcher(client, resolver);

      await expectFailure(
        fetcher.fetch(Uri.parse('https://example.com/start')),
        FetchFailureKind.blockedAddress,
      );
      expect(client.requests, hasLength(1));
    });

    test('blocks a redirect to a localhost name', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async => redirectResponse('http://localhost:8080/admin'),
      );
      final fetcher = buildFetcher(client, publicResolver());

      await expectFailure(
        fetcher.fetch(Uri.parse('https://example.com/start')),
        FetchFailureKind.blockedAddress,
      );
      expect(client.requests, hasLength(1));
    });

    test('rejects a redirect to a non-http scheme', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async => redirectResponse('file:///etc/passwd'),
      );
      final fetcher = buildFetcher(client, publicResolver());

      await expectFailure(
        fetcher.fetch(Uri.parse('https://example.com/start')),
        FetchFailureKind.invalidUrl,
      );
    });

    test('maps a malformed location to an invalid URL error', () async {
      for (final location in ['http://[::1', '//[::1/path']) {
        final client = FakeResearchHttpClient(
          (uri, headers) async => redirectResponse(location),
        );
        final fetcher = buildFetcher(client, publicResolver());

        await expectFailure(
          fetcher.fetch(Uri.parse('https://example.com/start')),
          FetchFailureKind.invalidUrl,
        );
      }
    });

    test('rejects a redirect with embedded credentials', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async =>
            redirectResponse('https://user:secret@other.example/'),
      );
      final fetcher = buildFetcher(client, publicResolver());

      await expectFailure(
        fetcher.fetch(Uri.parse('https://example.com/start')),
        FetchFailureKind.invalidUrl,
      );
    });

    test('treats a redirect without a location as an HTTP error', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async => bytesResponse(
          utf8.encode('moved'),
          statusCode: 302,
          headers: {'content-type': 'text/html'},
        ),
      );
      final fetcher = buildFetcher(client, publicResolver());

      final error = await expectFailure(
        fetcher.fetch(Uri.parse('https://example.com/start')),
        FetchFailureKind.httpErrorStatus,
      );
      expect(error.statusCode, 302);
    });
  });

  group('URL validation', () {
    test('rejects non-http schemes', () async {
      final fetcher = buildFetcher(
        FakeResearchHttpClient((uri, headers) async => textResponse('nope')),
        publicResolver(),
      );

      for (final url in [
        'ftp://example.com/file',
        'file:///etc/passwd',
        'javascript:alert(1)',
        'data:text/html,hello',
      ]) {
        await expectFailure(
          fetcher.fetch(Uri.parse(url)),
          FetchFailureKind.invalidUrl,
        );
      }
    });

    test('rejects a URL without a host', () async {
      final fetcher = buildFetcher(
        FakeResearchHttpClient((uri, headers) async => textResponse('nope')),
        publicResolver(),
      );

      await expectFailure(
        fetcher.fetch(Uri.parse('https:///path')),
        FetchFailureKind.invalidUrl,
      );
    });

    test('rejects embedded credentials', () async {
      final fetcher = buildFetcher(
        FakeResearchHttpClient((uri, headers) async => textResponse('nope')),
        publicResolver(),
      );

      await expectFailure(
        fetcher.fetch(Uri.parse('https://user:secret@example.com/')),
        FetchFailureKind.invalidUrl,
      );
    });

    test('rejects a relative URI', () async {
      final fetcher = buildFetcher(
        FakeResearchHttpClient((uri, headers) async => textResponse('nope')),
        publicResolver(),
      );

      await expectFailure(
        fetcher.fetch(Uri.parse('/just/a/path')),
        FetchFailureKind.invalidUrl,
      );
    });
  });

  group('address blocking at the first hop', () {
    test('blocks a private address', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async => textResponse('nope'),
      );
      final resolver = FakeHostResolver({
        'private.example': ['192.168.1.10'],
      });
      final fetcher = buildFetcher(client, resolver);

      await expectFailure(
        fetcher.fetch(Uri.parse('https://private.example/')),
        FetchFailureKind.blockedAddress,
      );
      expect(client.requests, isEmpty);
    });

    test(
      'blocks loopback, link-local, multicast and unspecified addresses',
      () async {
        const blocked = [
          '127.0.0.1',
          '::1',
          '169.254.1.1',
          'fe80::1',
          '224.0.0.1',
          'ff02::1',
          '0.0.0.0',
          '::',
          '::ffff:10.0.0.1',
        ];

        for (final address in blocked) {
          final client = FakeResearchHttpClient(
            (uri, headers) async => textResponse('nope'),
          );
          final resolver = FakeHostResolver({
            'target.example': [address],
          });
          final fetcher = buildFetcher(client, resolver);

          await expectFailure(
            fetcher.fetch(Uri.parse('https://target.example/')),
            FetchFailureKind.blockedAddress,
          );
          expect(
            client.requests,
            isEmpty,
            reason: '$address must not be fetched',
          );
        }
      },
    );

    test('blocks a host when any resolved address is blocked', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async => textResponse('nope'),
      );
      final resolver = FakeHostResolver({
        'mixed.example': [publicAddress, '10.0.0.1'],
      });
      final fetcher = buildFetcher(client, resolver);

      await expectFailure(
        fetcher.fetch(Uri.parse('https://mixed.example/')),
        FetchFailureKind.blockedAddress,
      );
    });

    test('blocks localhost-style names without resolving them', () async {
      for (final host in ['localhost', 'LOCALHOST', 'api.localhost.']) {
        final client = FakeResearchHttpClient(
          (uri, headers) async => textResponse('nope'),
        );
        final resolver = publicResolver();
        final fetcher = buildFetcher(client, resolver);

        await expectFailure(
          fetcher.fetch(Uri.parse('http://$host:8080/')),
          FetchFailureKind.blockedAddress,
        );
        expect(resolver.lookups, isEmpty);
        expect(client.requests, isEmpty);
      }
    });

    test('blocks an IPv4 literal without resolving it', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async => textResponse('nope'),
      );
      final resolver = publicResolver();
      final fetcher = buildFetcher(client, resolver);

      await expectFailure(
        fetcher.fetch(Uri.parse('http://127.0.0.1/')),
        FetchFailureKind.blockedAddress,
      );
      expect(resolver.lookups, isEmpty);
      expect(client.requests, isEmpty);
    });
  });

  group('headers', () {
    test('strips sensitive headers on a cross-host redirect', () async {
      final client = FakeResearchHttpClient((uri, headers) async {
        if (uri.host == 'example.com') {
          return redirectResponse('https://other.example/next');
        }
        return textResponse('ok');
      });
      final fetcher = buildFetcher(client, publicResolver());

      await fetcher.fetch(
        Uri.parse('https://example.com/start'),
        headers: {
          'Authorization': 'Bearer secret',
          'Cookie': 'session=1',
          'Proxy-Authorization': 'Basic abc',
          'X-Request-Id': 'keep-me',
        },
      );

      expect(client.requests, hasLength(2));
      expect(client.requests[0].header('authorization'), 'Bearer secret');
      expect(client.requests[1].header('authorization'), isNull);
      expect(client.requests[1].header('cookie'), isNull);
      expect(client.requests[1].header('proxy-authorization'), isNull);
      expect(client.requests[1].header('x-request-id'), 'keep-me');
    });

    test('keeps sensitive headers on a same-origin redirect', () async {
      final client = FakeResearchHttpClient((uri, headers) async {
        if (uri.path == '/start') {
          return redirectResponse('/next');
        }
        return textResponse('ok');
      });
      final fetcher = buildFetcher(client, publicResolver());

      await fetcher.fetch(
        Uri.parse('https://example.com/start'),
        headers: {'authorization': 'Bearer secret'},
      );

      expect(client.requests[1].header('authorization'), 'Bearer secret');
    });

    test(
      'keeps sensitive headers when only the default port is written',
      () async {
        final client = FakeResearchHttpClient((uri, headers) async {
          if (uri.path == '/start') {
            return redirectResponse('https://example.com/next');
          }
          return textResponse('ok');
        });
        final fetcher = buildFetcher(client, publicResolver());

        await fetcher.fetch(
          Uri.parse('https://example.com:443/start'),
          headers: {'authorization': 'Bearer secret'},
        );

        expect(client.requests[1].header('authorization'), 'Bearer secret');
      },
    );

    test('strips sensitive headers on an https to http downgrade', () async {
      final client = FakeResearchHttpClient((uri, headers) async {
        if (uri.path == '/start') {
          return redirectResponse('http://example.com/next');
        }
        return textResponse('ok');
      });
      final fetcher = buildFetcher(client, publicResolver());

      await fetcher.fetch(
        Uri.parse('https://example.com/start'),
        headers: {
          'Authorization': 'Bearer secret',
          'Cookie': 'session=1',
          'Proxy-Authorization': 'Basic abc',
        },
      );

      expect(client.requests, hasLength(2));
      expect(client.requests[0].header('authorization'), 'Bearer secret');
      expect(client.requests[1].header('authorization'), isNull);
      expect(client.requests[1].header('cookie'), isNull);
      expect(client.requests[1].header('proxy-authorization'), isNull);
    });

    test('strips sensitive headers when the port changes', () async {
      final client = FakeResearchHttpClient((uri, headers) async {
        if (uri.path == '/start') {
          return redirectResponse('https://example.com:8443/next');
        }
        return textResponse('ok');
      });
      final fetcher = buildFetcher(client, publicResolver());

      await fetcher.fetch(
        Uri.parse('https://example.com/start'),
        headers: {'authorization': 'Bearer secret'},
      );

      expect(client.requests, hasLength(2));
      expect(client.requests[1].uri.port, 8443);
      expect(client.requests[1].header('authorization'), isNull);
    });
  });

  group('failures', () {
    test('times out a request that never completes', () async {
      final never = Completer<ResearchHttpResponse>().future;
      final client = FakeResearchHttpClient((uri, headers) => never);
      final fetcher = buildFetcher(
        client,
        publicResolver(),
        requestTimeout: const Duration(milliseconds: 50),
      );

      final error = await expectFailure(
        fetcher.fetch(Uri.parse('https://example.com/')),
        FetchFailureKind.timeout,
      );
      expect(error.message, 'The request timed out.');
      expect(error.message, isNot(contains('example.com')));
    });

    test('times out a body that drips past the deadline', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async => ResearchHttpResponse(
          statusCode: 200,
          headers: const {'content-type': 'text/html'},
          body: Stream.periodic(
            const Duration(milliseconds: 30),
            (index) => utf8.encode('x'),
          ).take(10),
        ),
      );
      final fetcher = buildFetcher(
        client,
        publicResolver(),
        requestTimeout: const Duration(milliseconds: 100),
      );

      await expectFailure(
        fetcher.fetch(Uri.parse('https://example.com/')),
        FetchFailureKind.timeout,
      );
    });

    test('maps a client error to a safe network failure', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async => throw Exception('socket exploded'),
      );
      final fetcher = buildFetcher(client, publicResolver());

      final error = await expectFailure(
        fetcher.fetch(Uri.parse('https://example.com/')),
        FetchFailureKind.networkFailure,
      );
      expect(error.message, 'The network request failed.');
      expect(error.message, isNot(contains('socket exploded')));
    });

    test('maps a resolution error to a safe network failure', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async => textResponse('nope'),
      );
      final resolver = FakeHostResolver();
      final fetcher = buildFetcher(client, resolver);

      final error = await expectFailure(
        fetcher.fetch(Uri.parse('https://unknown.example/')),
        FetchFailureKind.networkFailure,
      );
      expect(error.message, isNot(contains('unknown.example')));
    });

    test('maps an error while reading the body to a network failure', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async => ResearchHttpResponse(
          statusCode: 200,
          headers: const {'content-type': 'text/html'},
          body: Stream.error(Exception('stream exploded')),
        ),
      );
      final fetcher = buildFetcher(client, publicResolver());

      await expectFailure(
        fetcher.fetch(Uri.parse('https://example.com/')),
        FetchFailureKind.networkFailure,
      );
    });

    test('rejects a body larger than the declared cap', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async => bytesResponse(
          utf8.encode('0123456789ABCDEF'),
          headers: {'content-type': 'text/html', 'content-length': '16'},
        ),
      );
      final fetcher = buildFetcher(
        client,
        publicResolver(),
        maxResponseBytes: 10,
      );

      await expectFailure(
        fetcher.fetch(Uri.parse('https://example.com/')),
        FetchFailureKind.responseTooLarge,
      );
    });

    test('truncates an oversized streamed body without a length', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async => ResearchHttpResponse(
          statusCode: 200,
          headers: const {'content-type': 'text/html'},
          body: Stream.fromIterable([
            utf8.encode('01234'),
            utf8.encode('56789'),
            utf8.encode('ABCDE'),
          ]),
        ),
      );
      final fetcher = buildFetcher(
        client,
        publicResolver(),
        maxResponseBytes: 10,
      );

      final page = await fetcher.fetch(Uri.parse('https://example.com/'));

      expect(page.text, '0123456789');
      expect(page.truncated, isTrue);
    });

    test('does not truncate a body exactly at the cap', () async {
      final client = FakeResearchHttpClient(
        (uri, headers) async => bytesResponse(
          utf8.encode('0123456789'),
          headers: {'content-type': 'text/html'},
        ),
      );
      final fetcher = buildFetcher(
        client,
        publicResolver(),
        maxResponseBytes: 10,
      );

      final page = await fetcher.fetch(Uri.parse('https://example.com/'));

      expect(page.text, '0123456789');
      expect(page.truncated, isFalse);
    });

    test('rejects unsupported content types', () async {
      for (final contentType in ['application/octet-stream', 'image/png', '']) {
        final client = FakeResearchHttpClient(
          (uri, headers) async => bytesResponse(
            [0x89, 0x50, 0x4E, 0x47],
            headers: contentType.isEmpty
                ? const {}
                : {'content-type': contentType},
          ),
        );
        final fetcher = buildFetcher(client, publicResolver());

        await expectFailure(
          fetcher.fetch(Uri.parse('https://example.com/')),
          FetchFailureKind.unsupportedContentType,
        );
      }
    });

    test('reports HTTP 404 and 500 as HTTP error statuses', () async {
      for (final statusCode in [404, 500]) {
        final client = FakeResearchHttpClient(
          (uri, headers) async => textResponse('error', statusCode: statusCode),
        );
        final fetcher = buildFetcher(client, publicResolver());

        final error = await expectFailure(
          fetcher.fetch(Uri.parse('https://example.com/')),
          FetchFailureKind.httpErrorStatus,
        );
        expect(error.statusCode, statusCode);
        expect(error.message, 'The server returned an error status.');
      }
    });
  });
}
