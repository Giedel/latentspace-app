import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'address_policy.dart';
import 'fetch_result.dart';
import 'host_resolver.dart';
import 'research_http_client.dart';

/// Fetches a single web page over HTTP(S) with SSRF and resource guards.
///
/// The fetcher validates the URL, resolves and checks every hop, follows
/// redirects manually and decodes only text-like content. It never touches a
/// concrete network: the HTTP client and host resolver are injected, so tests
/// run fully offline.
class WebPageFetcher {
  const WebPageFetcher({
    required this.client,
    required this.hostResolver,
    this.addressPolicy = const AddressPolicy(),
    this.requestTimeout = const Duration(seconds: 20),
    this.maxResponseBytes = 2 * 1024 * 1024,
    this.maxRedirects = 5,
  });

  static const _redirectStatusCodes = {301, 302, 303, 307, 308};
  static const _sensitiveHeaders = {
    'authorization',
    'cookie',
    'proxy-authorization',
  };
  static const _allowedContentTypes = {
    'text/html',
    'application/xhtml+xml',
    'text/plain',
    'application/json',
  };
  static const _defaultAccept =
      'text/html, application/xhtml+xml, text/plain, application/json';

  /// HTTP transport, injected so tests stay offline.
  final ResearchHttpClient client;

  /// Host name resolution, injected so tests never touch DNS.
  final HostResolver hostResolver;

  /// Address classification applied to every hop.
  final AddressPolicy addressPolicy;

  /// Deadline for the whole fetch, including redirects and body reads.
  final Duration requestTimeout;

  /// Hard cap for the response body.
  final int maxResponseBytes;

  /// Maximum number of redirects that are followed.
  final int maxRedirects;

  /// Fetches [uri] and returns the decoded final page.
  ///
  /// Only `http` and `https` URLs without embedded credentials are accepted.
  /// Every hop is resolved and checked against [AddressPolicy]. Redirects are
  /// followed manually, at most [maxRedirects] times, and sensitive headers
  /// are dropped as soon as the origin (scheme, host, port) changes.
  ///
  /// Throws a [FetchException] with a fixed, safe message on failure.
  Future<FetchedPage> fetch(
    Uri uri, {
    Map<String, String> headers = const {},
  }) async {
    final stopwatch = Stopwatch()..start();
    var current = _validate(uri);
    final requestHeaders = <String, String>{
      'accept': _defaultAccept,
      ...headers,
    };
    var redirects = 0;

    while (true) {
      await _ensureAllowedHost(current, stopwatch);
      final response = await _request(current, requestHeaders, stopwatch);
      final location = _header(response.headers, 'location');

      if (_redirectStatusCodes.contains(response.statusCode) &&
          location != null) {
        if (redirects >= maxRedirects) {
          await _discard(response.body);
          throw const FetchException(FetchFailureKind.tooManyRedirects);
        }
        await _discard(response.body);
        final Uri resolved;
        try {
          resolved = current.resolve(location);
        } on FormatException {
          throw const FetchException(FetchFailureKind.invalidUrl);
        }
        final next = _validate(resolved);
        if (!_sameOrigin(next, current)) {
          requestHeaders.removeWhere(
            (name, _) => _sensitiveHeaders.contains(name.toLowerCase()),
          );
        }
        current = next;
        redirects++;
        continue;
      }

      if (response.statusCode < 200 || response.statusCode >= 300) {
        await _discard(response.body);
        throw FetchException(
          FetchFailureKind.httpErrorStatus,
          statusCode: response.statusCode,
        );
      }

      final contentType = _parseContentType(response.headers);
      if (!_allowedContentTypes.contains(contentType.mimeType)) {
        await _discard(response.body);
        throw const FetchException(FetchFailureKind.unsupportedContentType);
      }

      final declaredLength = int.tryParse(
        _header(response.headers, 'content-length') ?? '',
      );
      if (declaredLength != null && declaredLength > maxResponseBytes) {
        await _discard(response.body);
        throw const FetchException(FetchFailureKind.responseTooLarge);
      }

      final read = await _readBody(
        response.body,
        stopwatch,
        contentType.charset,
      );
      return FetchedPage(
        finalUri: current,
        statusCode: response.statusCode,
        contentType: contentType.mimeType,
        text: read.text,
        truncated: read.truncated,
      );
    }
  }

  /// Validates a request URI and removes the fragment.
  Uri _validate(Uri uri) {
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') {
      throw const FetchException(FetchFailureKind.invalidUrl);
    }
    if (uri.host.isEmpty || uri.userInfo.isNotEmpty) {
      throw const FetchException(FetchFailureKind.invalidUrl);
    }
    return uri.removeFragment();
  }

  /// Rejects hosts that resolve to a non-public address.
  Future<void> _ensureAllowedHost(Uri uri, Stopwatch stopwatch) async {
    final host = _normalizeHostName(uri.host);
    if (host.isEmpty || _isLocalhostName(host)) {
      throw const FetchException(FetchFailureKind.blockedAddress);
    }

    final List<InternetAddress> addresses;
    final literal = InternetAddress.tryParse(host);
    if (literal != null) {
      addresses = [literal];
    } else {
      try {
        addresses = await hostResolver.resolve(host).timeout(
          _remaining(stopwatch),
        );
      } on FetchException {
        rethrow;
      } on TimeoutException {
        throw const FetchException(FetchFailureKind.timeout);
      } catch (_) {
        throw const FetchException(FetchFailureKind.networkFailure);
      }
    }

    if (addresses.isEmpty ||
        addresses.any(addressPolicy.isBlocked)) {
      throw const FetchException(FetchFailureKind.blockedAddress);
    }
  }

  Future<ResearchHttpResponse> _request(
    Uri uri,
    Map<String, String> headers,
    Stopwatch stopwatch,
  ) async {
    try {
      return await client
          .get(uri, headers: Map.unmodifiable(headers))
          .timeout(_remaining(stopwatch));
    } on FetchException {
      rethrow;
    } on TimeoutException {
      throw const FetchException(FetchFailureKind.timeout);
    } catch (_) {
      throw const FetchException(FetchFailureKind.networkFailure);
    }
  }

  /// Reads at most [maxResponseBytes] from [body].
  ///
  /// A stream that goes past the cap is cut and reported as truncated; a
  /// declared length above the cap is rejected before reading.
  Future<_BodyRead> _readBody(
    Stream<List<int>> body,
    Stopwatch stopwatch,
    String? charset,
  ) async {
    final builder = BytesBuilder(copy: false);
    var truncated = false;
    try {
      await for (final chunk in body.timeout(_remaining(stopwatch))) {
        if (stopwatch.elapsed >= requestTimeout) {
          throw const FetchException(FetchFailureKind.timeout);
        }
        final room = maxResponseBytes - builder.length;
        if (chunk.length > room) {
          if (room > 0) {
            builder.add(chunk.sublist(0, room));
          }
          truncated = true;
          break;
        }
        builder.add(chunk);
      }
    } on FetchException {
      rethrow;
    } on TimeoutException {
      throw const FetchException(FetchFailureKind.timeout);
    } catch (_) {
      throw const FetchException(FetchFailureKind.networkFailure);
    }
    return _BodyRead(_decode(builder.takeBytes(), charset), truncated);
  }

  static String _decode(List<int> bytes, String? charset) {
    final encoding = charset == null ? null : Encoding.getByName(charset);
    if (encoding != null) {
      try {
        return encoding.decode(bytes);
      } on FormatException {
        // Fall through to a lossy UTF-8 decode.
      }
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  /// Cancels an unused response body so the connection is released.
  static Future<void> _discard(Stream<List<int>> body) async {
    try {
      final subscription = body.listen(null, onError: (Object _) {});
      await subscription.cancel();
    } catch (_) {
      // A body that cannot be cancelled does not change the outcome.
    }
  }

  Duration _remaining(Stopwatch stopwatch) {
    final remaining = requestTimeout - stopwatch.elapsed;
    if (remaining <= Duration.zero) {
      throw const FetchException(FetchFailureKind.timeout);
    }
    return remaining;
  }

  /// Whether two URIs share scheme, host and port.
  ///
  /// [Uri.port] is the effective port, so an explicit default port equals an
  /// implicit one. A different origin includes a scheme downgrade or a port
  /// change on the same host.
  static bool _sameOrigin(Uri a, Uri b) =>
      a.scheme.toLowerCase() == b.scheme.toLowerCase() &&
      a.host.toLowerCase() == b.host.toLowerCase() &&
      a.port == b.port;

  static String _normalizeHostName(String host) {
    var normalized = host.toLowerCase();
    while (normalized.endsWith('.')) {
      normalized = normalized.substring(0, normalized.length - 1);
    }
    return normalized;
  }

  static bool _isLocalhostName(String host) =>
      host == 'localhost' || host.endsWith('.localhost');

  static String? _header(Map<String, String> headers, String name) {
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == name) {
        return entry.value;
      }
    }
    return null;
  }

  static _ContentType _parseContentType(Map<String, String> headers) {
    final raw = _header(headers, 'content-type') ?? '';
    final parts = raw.split(';');
    final mimeType = parts.first.trim().toLowerCase();
    String? charset;
    for (final part in parts.skip(1)) {
      final pieces = part.split('=');
      if (pieces.length == 2 &&
          pieces[0].trim().toLowerCase() == 'charset') {
        charset = pieces[1].trim().replaceAll('"', '');
      }
    }
    return _ContentType(mimeType, charset);
  }
}

class _ContentType {
  const _ContentType(this.mimeType, this.charset);

  final String mimeType;
  final String? charset;
}

class _BodyRead {
  const _BodyRead(this.text, this.truncated);

  final String text;
  final bool truncated;
}
