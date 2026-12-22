/// Why a research fetch failed.
enum FetchFailureKind {
  invalidUrl,
  blockedAddress,
  tooManyRedirects,
  timeout,
  networkFailure,
  responseTooLarge,
  unsupportedContentType,
  httpErrorStatus,
}

/// A typed, safe fetch failure.
///
/// Messages are fixed per kind and never include the host, the address, a
/// socket error or any other internal detail.
class FetchException implements Exception {
  const FetchException(this.kind, {this.statusCode});

  final FetchFailureKind kind;

  /// Final HTTP status for [FetchFailureKind.httpErrorStatus].
  final int? statusCode;

  String get message => switch (kind) {
    FetchFailureKind.invalidUrl => 'The URL is not a valid http or https URL.',
    FetchFailureKind.blockedAddress => 'The address is not allowed.',
    FetchFailureKind.tooManyRedirects => 'Too many redirects.',
    FetchFailureKind.timeout => 'The request timed out.',
    FetchFailureKind.networkFailure => 'The network request failed.',
    FetchFailureKind.responseTooLarge => 'The response is too large.',
    FetchFailureKind.unsupportedContentType =>
      'The response content type is not supported.',
    FetchFailureKind.httpErrorStatus => 'The server returned an error status.',
  };

  @override
  String toString() => 'FetchException(${kind.name}): $message';
}

/// Immutable result of a successful fetch.
class FetchedPage {
  const FetchedPage({
    required this.finalUri,
    required this.statusCode,
    required this.contentType,
    required this.text,
    required this.truncated,
  });

  /// URL of the final response, after redirects and without the fragment.
  final Uri finalUri;
  final int statusCode;

  /// MIME type of the final response, without parameters.
  final String contentType;

  /// Decoded response body, possibly truncated at the size cap.
  final String text;

  /// Whether the body was cut at the size cap.
  final bool truncated;
}
