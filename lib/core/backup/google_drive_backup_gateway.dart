import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

import 'cloud_backup_gateway.dart';

/// Google Drive REST v3 backup gateway scoped strictly to `appDataFolder`.
///
/// Files uploaded here are hidden from the user's normal Drive folders and
/// accessible only by LatentSpace. Uses the existing `http` package rather than
/// pulling in the full `googleapis` dependency tree.
class GoogleDriveBackupGateway implements CloudBackupGateway {
  GoogleDriveBackupGateway({http.Client? httpClient, GoogleSignIn? signIn})
    : _http = httpClient ?? http.Client(),
      _signIn = signIn ?? GoogleSignIn.instance;

  static const String appDataScope =
      'https://www.googleapis.com/auth/drive.appdata';
  static const String _filesEndpoint = 'https://www.googleapis.com/drive/v3/files';
  static const String _uploadEndpoint =
      'https://www.googleapis.com/upload/drive/v3/files';
  static const Duration _timeout = Duration(seconds: 30);

  final http.Client _http;
  final GoogleSignIn _signIn;

  Future<void>? _initFuture;
  GoogleSignInAccount? _account;

  Future<void> _ensureInitialized() {
    return _initFuture ??= _signIn.initialize();
  }

  @override
  Future<CloudAccount?> currentAccount() async {
    try {
      await _ensureInitialized();
      _account ??= await _signIn.attemptLightweightAuthentication();
      final account = _account;
      if (account == null) return null;
      return CloudAccount(email: account.email, displayName: account.displayName);
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) return null;
      throw const CloudBackupException(
        CloudBackupErrorCode.authFailed,
        'Could not check your Google account.',
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<CloudAccount?> signIn() async {
    try {
      await _ensureInitialized();
      final account = await _signIn.authenticate(scopeHint: const [appDataScope]);
      await account.authorizationClient.authorizeScopes(const [appDataScope]);
      _account = account;
      return CloudAccount(email: account.email, displayName: account.displayName);
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) return null;
      throw const CloudBackupException(
        CloudBackupErrorCode.authFailed,
        'Google sign-in failed. Check your connection and try again.',
      );
    } on SocketException {
      throw const CloudBackupException(
        CloudBackupErrorCode.offline,
        'You appear to be offline.',
      );
    } on TimeoutException {
      throw const CloudBackupException(
        CloudBackupErrorCode.timeout,
        'Google sign-in timed out.',
      );
    } catch (_) {
      throw const CloudBackupException(
        CloudBackupErrorCode.authFailed,
        'Google sign-in is not available right now.',
      );
    }
  }

  @override
  Future<void> signOut() async {
    await _ensureInitialized();
    _account = null;
    await _signIn.signOut();
  }

  @override
  Future<List<CloudBackupEntry>> listBackups() async {
    final headers = await _authHeaders();
    final uri = Uri.parse(_filesEndpoint).replace(
      queryParameters: const {
        'spaces': 'appDataFolder',
        'pageSize': '50',
        'orderBy': 'createdTime desc',
        'fields': 'files(id,name,createdTime,size)',
      },
    );
    final response = await _send(() => _http.get(uri, headers: headers));
    _throwIfError(response);

    final decoded = jsonDecode(response.body) as Map<String, Object?>;
    final files = (decoded['files'] as List<Object?>?) ?? const [];
    final entries = <CloudBackupEntry>[];
    for (final raw in files) {
      if (raw is! Map<String, Object?>) continue;
      final entry = parseDriveEntry(raw);
      if (entry != null) entries.add(entry);
    }
    entries.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return entries;
  }

  @override
  Future<CloudBackupEntry> uploadBackup({
    required File file,
    required String fileName,
  }) async {
    final headers = await _authHeaders();
    final bytes = await file.readAsBytes();
    final boundary = 'latentspace-${DateTime.now().microsecondsSinceEpoch}';
    final metadata = jsonEncode({
      'name': fileName,
      'parents': ['appDataFolder'],
    });

    final body = BytesBuilder(copy: false)
      ..add(utf8.encode('--$boundary\r\n'))
      ..add(utf8.encode('Content-Type: application/json; charset=UTF-8\r\n\r\n'))
      ..add(utf8.encode(metadata))
      ..add(utf8.encode('\r\n--$boundary\r\n'))
      ..add(utf8.encode('Content-Type: application/vnd.sqlite3\r\n\r\n'))
      ..add(bytes)
      ..add(utf8.encode('\r\n--$boundary--\r\n'));

    final uri = Uri.parse(_uploadEndpoint).replace(
      queryParameters: const {
        'uploadType': 'multipart',
        'fields': 'id,name,createdTime,size',
      },
    );
    final response = await _send(
      () => _http.post(
        uri,
        headers: {
          ...headers,
          'Content-Type': 'multipart/related; boundary=$boundary',
        },
        body: body.takeBytes(),
      ),
    );
    _throwIfError(response);

    final decoded = jsonDecode(response.body) as Map<String, Object?>;
    final entry = parseDriveEntry(decoded);
    if (entry == null) {
      throw const CloudBackupException(
        CloudBackupErrorCode.failed,
        'Google Drive returned an unexpected response.',
      );
    }
    return entry;
  }

  @override
  Future<Stream<List<int>>> downloadBackup(CloudBackupEntry entry) async {
    final headers = await _authHeaders();
    final uri = Uri.parse('$_filesEndpoint/${Uri.encodeComponent(entry.id)}')
        .replace(queryParameters: const {'alt': 'media'});
    final request = http.Request('GET', uri)..headers.addAll(headers);
    try {
      final streamed = await _http.send(request).timeout(_timeout);
      if (streamed.statusCode >= 200 && streamed.statusCode < 300) {
        return streamed.stream;
      }
      await streamed.stream.drain<void>();
      _throwForStatus(streamed.statusCode);
    } on CloudBackupException {
      rethrow;
    } on SocketException {
      throw const CloudBackupException(
        CloudBackupErrorCode.offline,
        'You appear to be offline.',
      );
    } on TimeoutException {
      throw const CloudBackupException(
        CloudBackupErrorCode.timeout,
        'Download timed out.',
      );
    } catch (_) {
      throw const CloudBackupException(
        CloudBackupErrorCode.failed,
        'Could not download backup from Google Drive.',
      );
    }
  }

  @override
  Future<void> deleteBackup(CloudBackupEntry entry) async {
    final headers = await _authHeaders();
    final uri = Uri.parse('$_filesEndpoint/${Uri.encodeComponent(entry.id)}');
    final response = await _send(() => _http.delete(uri, headers: headers));
    if (response.statusCode == 404) return;
    _throwIfError(response);
  }

  /// Parses one Drive `files` JSON object into a [CloudBackupEntry].
  static CloudBackupEntry? parseDriveEntry(Map<String, Object?> json) {
    final id = json['id'];
    final name = json['name'];
    if (id is! String || id.isEmpty || name is! String || name.isEmpty) {
      return null;
    }
    final rawCreated = json['createdTime'];
    final createdAt = rawCreated is String
        ? DateTime.tryParse(rawCreated)?.toUtc() ?? DateTime.now().toUtc()
        : DateTime.now().toUtc();
    final rawSize = json['size'];
    final sizeInBytes = switch (rawSize) {
      int value => value,
      String value => int.tryParse(value) ?? 0,
      _ => 0,
    };
    return CloudBackupEntry(
      id: id,
      name: name,
      createdAt: createdAt,
      sizeInBytes: sizeInBytes,
    );
  }

  Future<Map<String, String>> _authHeaders() async {
    await _ensureInitialized();
    final account = _account;
    if (account == null) {
      throw const CloudBackupException(
        CloudBackupErrorCode.notSignedIn,
        'Connect Google Drive first.',
      );
    }
    try {
      final headers = await account.authorizationClient.authorizationHeaders(
        const [appDataScope],
        promptIfNecessary: true,
      );
      if (headers == null) {
        throw const CloudBackupException(
          CloudBackupErrorCode.authFailed,
          'Google Drive permission was not granted.',
        );
      }
      return headers;
    } on CloudBackupException {
      rethrow;
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) {
        throw const CloudBackupException(
          CloudBackupErrorCode.cancelled,
          'Authorization was cancelled.',
        );
      }
      throw const CloudBackupException(
        CloudBackupErrorCode.authFailed,
        'Could not authorize Google Drive access.',
      );
    }
  }

  Future<http.Response> _send(Future<http.Response> Function() request) async {
    try {
      return await request().timeout(_timeout);
    } on SocketException {
      throw const CloudBackupException(
        CloudBackupErrorCode.offline,
        'You appear to be offline.',
      );
    } on TimeoutException {
      throw const CloudBackupException(
        CloudBackupErrorCode.timeout,
        'The request to Google Drive timed out.',
      );
    } on http.ClientException {
      throw const CloudBackupException(
        CloudBackupErrorCode.failed,
        'Network error while contacting Google Drive.',
      );
    }
  }

  void _throwIfError(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) return;
    _throwForStatus(response.statusCode);
  }

  Never _throwForStatus(int statusCode) {
    switch (statusCode) {
      case 401:
        throw const CloudBackupException(
          CloudBackupErrorCode.authFailed,
          'Your Google Drive session expired. Please sign in again.',
        );
      case 403:
        throw const CloudBackupException(
          CloudBackupErrorCode.quotaExceeded,
          'Google Drive denied the request or storage quota is full.',
        );
      case 404:
        throw const CloudBackupException(
          CloudBackupErrorCode.notFound,
          'That backup is no longer in Google Drive.',
        );
      default:
        throw const CloudBackupException(
          CloudBackupErrorCode.failed,
          'Google Drive could not complete the request.',
        );
    }
  }
}
