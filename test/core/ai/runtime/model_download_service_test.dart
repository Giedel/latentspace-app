import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:latentspace/core/ai/runtime/model_manager/model_download_service.dart';
import 'package:latentspace/core/ai/runtime/model_manager/supported_model.dart';

const _headroomBytes = 256 * 1024 * 1024;

class _RecordingHttpClient extends http.BaseClient {
  _RecordingHttpClient(this._respond);

  final Future<http.StreamedResponse> Function(http.BaseRequest request)
  _respond;
  final List<http.BaseRequest> requests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request);
    return _respond(request);
  }
}

void main() {
  group('ModelDownloadService', () {
    late Directory directory;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('model-download-test');
    });

    tearDown(() async {
      await directory.delete(recursive: true);
    });

    test('streams a verified model and reports progress', () async {
      final bytes = utf8.encode('verified model bundle');
      final client = _RecordingHttpClient(
        (_) async => http.StreamedResponse(
          Stream.fromIterable([bytes.sublist(0, 8), bytes.sublist(8)]),
          200,
          headers: {'content-length': '${bytes.length}'},
        ),
      );
      final service = _service(
        client,
        availableStorageBytes: () async => bytes.length + _headroomBytes,
      );
      final progress = <ModelDownloadProgress>[];

      final file = await service.download(
        _model(bytes),
        directory,
        onProgress: progress.add,
      );

      expect(await file.readAsBytes(), bytes);
      expect(file.path, '${directory.path}/model.litertlm');
      expect(await File('${file.path}.part').exists(), isFalse);
      expect(progress.last.receivedBytes, bytes.length);
      expect(progress.last.totalBytes, bytes.length);
      expect(progress.last.isTotalKnown, isTrue);
    });

    test('cancelling a transfer preserves its partial file for resume', () async {
      final bytes = utf8.encode('complete model bundle');
      final firstChunk = bytes.sublist(0, 7);
      final responseBody = StreamController<List<int>>();
      var requestCount = 0;
      final client = _RecordingHttpClient((request) async {
        requestCount++;
        if (requestCount == 1) {
          return http.StreamedResponse(
            responseBody.stream,
            200,
            headers: {'content-length': '${bytes.length}'},
            request: request,
          );
        }
        final remainder = bytes.sublist(firstChunk.length);
        return http.StreamedResponse(
          Stream.value(remainder),
          206,
          headers: {
            'content-range':
                'bytes ${firstChunk.length}-${bytes.length - 1}/${bytes.length}',
            'content-length': '${remainder.length}',
          },
          request: request,
        );
      });
      final service = _service(
        client,
        availableStorageBytes: () async => bytes.length + _headroomBytes,
      );

      final firstDownload = service.download(
        _model(bytes),
        directory,
        onProgress: (progress) {
          if (progress.receivedBytes == firstChunk.length) {
            service.cancelDownload();
          }
        },
      );
      await Future<void>.delayed(Duration.zero);
      responseBody.add(firstChunk);

      await expectLater(
        firstDownload,
        throwsA(isA<ModelDownloadCancelledException>()),
      );
      expect(
        await File('${directory.path}/model.litertlm.part').readAsBytes(),
        firstChunk,
      );

      final file = await service.download(
        _model(bytes),
        directory,
        onProgress: (_) {},
      );

      expect(
        client.requests.last.headers['range'],
        'bytes=${firstChunk.length}-',
      );
      expect(await file.readAsBytes(), bytes);
      await responseBody.close();
    });

    test(
      'resumes a partial file when the server validates the range',
      () async {
        final bytes = utf8.encode('complete model bundle');
        final prefixLength = 7;
        final partial = File('${directory.path}/model.litertlm.part');
        await partial.writeAsBytes(bytes.sublist(0, prefixLength));
        late _RecordingHttpClient client;
        client = _RecordingHttpClient((request) async {
          final remainder = bytes.sublist(prefixLength);
          return http.StreamedResponse(
            Stream.value(remainder),
            206,
            headers: {
              'content-range':
                  'bytes $prefixLength-${bytes.length - 1}/${bytes.length}',
              'content-length': '${remainder.length}',
            },
            request: request,
          );
        });
        final service = _service(
          client,
          availableStorageBytes: () async =>
              bytes.length - prefixLength + _headroomBytes,
        );

        final file = await service.download(
          _model(bytes),
          directory,
          onProgress: (_) {},
        );

        expect(client.requests.single.headers['range'], 'bytes=$prefixLength-');
        expect(await file.readAsBytes(), bytes);
        expect(await partial.exists(), isFalse);
      },
    );

    test(
      'restarts from zero when the server ignores a range request',
      () async {
        final bytes = utf8.encode('complete model bundle');
        final partial = File('${directory.path}/model.litertlm.part');
        await partial.writeAsBytes(bytes.sublist(0, 5));
        final client = _RecordingHttpClient(
          (_) async => http.StreamedResponse(
            Stream.value(bytes),
            200,
            headers: {'content-length': '${bytes.length}'},
          ),
        );
        final service = _service(
          client,
          availableStorageBytes: () async => bytes.length + _headroomBytes,
        );

        final file = await service.download(
          _model(bytes),
          directory,
          onProgress: (_) {},
        );

        expect(client.requests.single.headers['range'], 'bytes=5-');
        expect(await file.readAsBytes(), bytes);
      },
    );

    test(
      'rejects an invalid range response without changing the partial file',
      () async {
        final bytes = utf8.encode('complete model bundle');
        final prefix = bytes.sublist(0, 5);
        final partial = File('${directory.path}/model.litertlm.part');
        await partial.writeAsBytes(prefix);
        final client = _RecordingHttpClient(
          (_) async => http.StreamedResponse(
            Stream.value(bytes.sublist(5)),
            206,
            headers: {
              'content-range': 'bytes 4-${bytes.length - 1}/${bytes.length}',
            },
          ),
        );
        final service = _service(
          client,
          availableStorageBytes: () async => bytes.length + _headroomBytes,
        );

        await expectLater(
          service.download(_model(bytes), directory, onProgress: (_) {}),
          throwsA(isA<ModelDownloadException>()),
        );

        expect(await partial.readAsBytes(), prefix);
        expect(
          await File('${directory.path}/model.litertlm').exists(),
          isFalse,
        );
      },
    );

    test('rejects HTTP errors without creating a model file', () async {
      final bytes = utf8.encode('model');
      final client = _RecordingHttpClient(
        (_) async => http.StreamedResponse(const Stream.empty(), 503),
      );
      final service = _service(
        client,
        availableStorageBytes: () async => bytes.length + _headroomBytes,
      );

      await expectLater(
        service.download(_model(bytes), directory, onProgress: (_) {}),
        throwsA(isA<ModelDownloadException>()),
      );

      expect(await File('${directory.path}/model.litertlm').exists(), isFalse);
    });

    test('preserves truncated data so a later attempt can resume', () async {
      final bytes = utf8.encode('complete model bundle');
      final received = bytes.sublist(0, 6);
      final client = _RecordingHttpClient(
        (_) async => http.StreamedResponse(
          Stream.value(received),
          200,
          headers: {'content-length': '${bytes.length}'},
        ),
      );
      final service = _service(
        client,
        availableStorageBytes: () async => bytes.length + _headroomBytes,
      );

      await expectLater(
        service.download(_model(bytes), directory, onProgress: (_) {}),
        throwsA(isA<ModelDownloadException>()),
      );

      expect(
        await File('${directory.path}/model.litertlm.part').readAsBytes(),
        received,
      );
      expect(await File('${directory.path}/model.litertlm').exists(), isFalse);
    });

    test(
      'removes a complete download when its checksum does not match',
      () async {
        final bytes = utf8.encode('untrusted model bundle');
        final client = _RecordingHttpClient(
          (_) async => http.StreamedResponse(Stream.value(bytes), 200),
        );
        final service = _service(
          client,
          availableStorageBytes: () async => bytes.length + _headroomBytes,
        );

        await expectLater(
          service.download(
            _model(bytes, checksum: List.filled(64, '0').join()),
            directory,
            onProgress: (_) {},
          ),
          throwsA(isA<ModelDownloadException>()),
        );

        expect(
          await File('${directory.path}/model.litertlm.part').exists(),
          isFalse,
        );
        expect(
          await File('${directory.path}/model.litertlm').exists(),
          isFalse,
        );
      },
    );

    test(
      'rejects insufficient storage before writing response bytes',
      () async {
        final bytes = utf8.encode('model bundle');
        final client = _RecordingHttpClient(
          (_) async => http.StreamedResponse(Stream.value(bytes), 200),
        );
        final service = _service(
          client,
          availableStorageBytes: () async => bytes.length + _headroomBytes - 1,
        );

        await expectLater(
          service.download(_model(bytes), directory, onProgress: (_) {}),
          throwsA(isA<ModelDownloadException>()),
        );

        expect(
          await File('${directory.path}/model.litertlm.part').exists(),
          isFalse,
        );
        expect(
          await File('${directory.path}/model.litertlm').exists(),
          isFalse,
        );
      },
    );
  });
}

ModelDownloadService _service(
  http.Client client, {
  required Future<int> Function() availableStorageBytes,
}) => ModelDownloadService(
  client: client,
  availableStorageBytes: availableStorageBytes,
);

SupportedModel _model(List<int> bytes, {String? checksum}) => SupportedModel(
  id: 'test-model',
  displayName: 'Test Model',
  artifactUri: Uri.parse('https://example.com/model.litertlm'),
  fileSizeBytes: bytes.length,
  sha256: checksum ?? sha256.convert(bytes).toString(),
  licenseId: 'Apache-2.0',
  licenseUri: Uri.parse('https://example.com/license'),
  minimumAndroidApi: 24,
  estimatedPeakMemoryBytes: 1,
);
