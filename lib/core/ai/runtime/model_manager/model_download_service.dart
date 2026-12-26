import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:http/http.dart' as http;

import 'model_file_manager.dart';
import 'supported_model.dart';

const _storageHeadroomBytes = 256 * 1024 * 1024;
const _downloadInactivityTimeout = Duration(seconds: 30);

class ModelDownloadProgress {
  const ModelDownloadProgress({
    required this.receivedBytes,
    required this.totalBytes,
    required this.isTotalKnown,
  });

  final int receivedBytes;
  final int totalBytes;
  final bool isTotalKnown;
}

class ModelDownloadException implements Exception {
  const ModelDownloadException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ModelDownloadCancelledException extends ModelDownloadException {
  const ModelDownloadCancelledException() : super('Download cancelled.');
}

class ModelDownloadService {
  ModelDownloadService({
    http.Client? client,
    Future<int> Function()? availableStorageBytes,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null,
       _availableStorageBytes =
           availableStorageBytes ?? ModelFileManager().getAvailableStorageBytes;

  final http.Client _client;
  final bool _ownsClient;
  final Future<int> Function() _availableStorageBytes;
  Completer<void>? _activeCancellation;

  void cancelDownload() {
    final cancellation = _activeCancellation;
    if (cancellation != null && !cancellation.isCompleted) {
      cancellation.complete();
    }
  }

  Future<File> download(
    SupportedModel model,
    Directory modelDirectory, {
    required void Function(ModelDownloadProgress) onProgress,
  }) async {
    if (_activeCancellation != null) {
      throw const ModelDownloadException('A model download is already active.');
    }
    final cancellation = Completer<void>();
    _activeCancellation = cancellation;
    try {
      return await _download(
        model,
        modelDirectory,
        cancellation: cancellation,
        onProgress: onProgress,
      );
    } finally {
      if (identical(_activeCancellation, cancellation)) {
        _activeCancellation = null;
      }
    }
  }

  Future<File> _download(
    SupportedModel model,
    Directory modelDirectory, {
    required Completer<void> cancellation,
    required void Function(ModelDownloadProgress) onProgress,
  }) async {
    _validateModel(model);
    await modelDirectory.create(recursive: true);

    final fileName = model.artifactUri.pathSegments.last;
    final targetFile = File('${modelDirectory.path}/$fileName');
    final partialFile = File('${targetFile.path}.part');

    if (await _hasValidContents(targetFile, model)) {
      onProgress(_progress(model.fileSizeBytes, model.fileSizeBytes));
      return targetFile;
    }

    var resumeOffset = 0;
    if (await partialFile.exists()) {
      resumeOffset = await partialFile.length();
      if (resumeOffset > model.fileSizeBytes) {
        await partialFile.delete();
        resumeOffset = 0;
      } else if (resumeOffset == model.fileSizeBytes) {
        if (await _hasValidContents(partialFile, model)) {
          await partialFile.rename(targetFile.path);
          onProgress(_progress(model.fileSizeBytes, model.fileSizeBytes));
          return targetFile;
        }
        await partialFile.delete();
        resumeOffset = 0;
      }
    }

    final request = http.Request('GET', model.artifactUri)
      ..headers['accept-encoding'] = 'identity';
    if (resumeOffset > 0) {
      request.headers['range'] = 'bytes=$resumeOffset-';
    }

    final response = await _client.send(request);
    if (cancellation.isCompleted) {
      await _cancelResponse(response);
      throw const ModelDownloadCancelledException();
    }
    final writeOffset = await _responseWriteOffset(
      response,
      requestedOffset: resumeOffset,
      expectedSize: model.fileSizeBytes,
    );
    final contentEncoding = _header(response.headers, 'content-encoding');
    if (contentEncoding != null &&
        contentEncoding.toLowerCase() != 'identity') {
      await _cancelResponse(response);
      throw const ModelDownloadException(
        'The model server returned an encoded file that cannot be verified.',
      );
    }

    final expectedResponseBytes = model.fileSizeBytes - writeOffset;
    final contentLength = _header(response.headers, 'content-length');
    if (contentLength != null &&
        int.tryParse(contentLength) != expectedResponseBytes) {
      await _cancelResponse(response);
      throw const ModelDownloadException(
        'The model server returned an unexpected file size.',
      );
    }

    late final int availableBytes;
    try {
      availableBytes = await _availableStorageBytes();
    } on Object {
      await _cancelResponse(response);
      rethrow;
    }
    if (availableBytes < expectedResponseBytes + _storageHeadroomBytes) {
      await _cancelResponse(response);
      throw const ModelDownloadException(
        'There is not enough free storage to download this model. Free space and retry.',
      );
    }
    if (cancellation.isCompleted) {
      await _cancelResponse(response);
      throw const ModelDownloadCancelledException();
    }

    late final IOSink sink;
    try {
      sink = partialFile.openWrite(
        mode: writeOffset == 0 ? FileMode.write : FileMode.append,
      );
    } on Object {
      await _cancelResponse(response);
      rethrow;
    }
    var receivedBytes = writeOffset;

    try {
      onProgress(_progress(receivedBytes, model.fileSizeBytes));
      receivedBytes = await _writeResponse(
        response.stream,
        sink,
        receivedBytes: receivedBytes,
        expectedSize: model.fileSizeBytes,
        cancellation: cancellation,
        onProgress: onProgress,
      );
      await sink.flush();
    } on ModelDownloadCancelledException {
      rethrow;
    } on TimeoutException {
      throw const ModelDownloadException(
        'The download paused after a network timeout. Retry to resume it.',
      );
    } finally {
      await sink.close();
    }

    if (await partialFile.length() != model.fileSizeBytes) {
      throw const ModelDownloadException(
        'The model download is incomplete. Retry to resume it.',
      );
    }

    if (!await _hasValidContents(partialFile, model)) {
      await partialFile.delete();
      throw const ModelDownloadException(
        'The downloaded model failed its integrity check. The partial file was removed.',
      );
    }

    await partialFile.rename(targetFile.path);
    onProgress(_progress(model.fileSizeBytes, model.fileSizeBytes));
    return targetFile;
  }

  Future<int> _writeResponse(
    Stream<List<int>> stream,
    IOSink sink, {
    required int receivedBytes,
    required int expectedSize,
    required Completer<void> cancellation,
    required void Function(ModelDownloadProgress) onProgress,
  }) async {
    final completed = Completer<void>();
    late final StreamSubscription<List<int>> subscription;
    subscription = stream
        .timeout(_downloadInactivityTimeout)
        .listen(
          (chunk) {
            if (completed.isCompleted) return;
            if (receivedBytes + chunk.length > expectedSize) {
              unawaited(subscription.cancel());
              completed.completeError(
                const ModelDownloadException(
                  'The model server returned more data than expected.',
                ),
              );
              return;
            }
            if (chunk.isEmpty) return;
            try {
              sink.add(chunk);
              receivedBytes += chunk.length;
              onProgress(_progress(receivedBytes, expectedSize));
            } on Object catch (error, stackTrace) {
              unawaited(subscription.cancel());
              completed.completeError(error, stackTrace);
            }
          },
          onError: (Object error, StackTrace stackTrace) {
            if (!completed.isCompleted) {
              completed.completeError(error, stackTrace);
            }
          },
          onDone: () {
            if (!completed.isCompleted) completed.complete();
          },
          cancelOnError: true,
        );
    unawaited(
      cancellation.future.then((_) async {
        await subscription.cancel();
        if (!completed.isCompleted) {
          completed.completeError(const ModelDownloadCancelledException());
        }
      }),
    );

    try {
      await completed.future;
      await sink.flush();
      return receivedBytes;
    } finally {
      await subscription.cancel();
    }
  }

  Future<int> _responseWriteOffset(
    http.StreamedResponse response, {
    required int requestedOffset,
    required int expectedSize,
  }) async {
    if (response.statusCode == 200) return 0;

    if (response.statusCode == 206 && requestedOffset > 0) {
      final range = _header(response.headers, 'content-range');
      final match = range == null
          ? null
          : RegExp(
              r'^bytes (\d+)-(\d+)/(\d+)$',
              caseSensitive: false,
            ).firstMatch(range);
      if (match != null &&
          int.parse(match[1]!) == requestedOffset &&
          int.parse(match[2]!) == expectedSize - 1 &&
          int.parse(match[3]!) == expectedSize) {
        return requestedOffset;
      }

      await _cancelResponse(response);
      throw const ModelDownloadException(
        'The model server returned an invalid resume response. Retry the download.',
      );
    }

    await _cancelResponse(response);
    throw ModelDownloadException(
      'The model server returned HTTP ${response.statusCode}.',
    );
  }

  Future<bool> _hasValidContents(File file, SupportedModel model) async {
    if (!await file.exists() || await file.length() != model.fileSizeBytes) {
      return false;
    }
    final digest = await crypto.sha256.bind(file.openRead()).first;
    return digest.toString() == model.sha256;
  }

  ModelDownloadProgress _progress(int receivedBytes, int totalBytes) =>
      ModelDownloadProgress(
        receivedBytes: receivedBytes,
        totalBytes: totalBytes,
        isTotalKnown: true,
      );

  String? _header(Map<String, String> headers, String name) {
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == name) return entry.value;
    }
    return null;
  }

  Future<void> _cancelResponse(http.StreamedResponse response) async {
    await response.stream.listen((_) {}).cancel();
  }

  void _validateModel(SupportedModel model) {
    final fileName = model.artifactUri.pathSegments.isEmpty
        ? ''
        : model.artifactUri.pathSegments.last;
    if (model.artifactUri.scheme != 'https' ||
        model.fileSizeBytes <= 0 ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(model.sha256) ||
        !fileName.endsWith('.litertlm')) {
      throw const ModelDownloadException(
        'The selected model has invalid download metadata.',
      );
    }
  }

  void close() {
    cancelDownload();
    if (_ownsClient) _client.close();
  }
}
