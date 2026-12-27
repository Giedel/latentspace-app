import 'package:flutter/services.dart';

class ModelDownloadLocation {
  const ModelDownloadLocation({
    required this.modelPath,
    required this.temporaryPath,
    required this.availableBytes,
  });

  final String modelPath;
  final String temporaryPath;
  final int availableBytes;

  factory ModelDownloadLocation.fromMap(Map<Object?, Object?> map) {
    return ModelDownloadLocation(
      modelPath: map['modelPath'] as String,
      temporaryPath: map['temporaryPath'] as String,
      availableBytes: (map['availableBytes'] as num?)?.toInt() ?? 0,
    );
  }
}

class ModelDownloadSnapshot {
  const ModelDownloadSnapshot({
    required this.status,
    this.downloadedBytes = 0,
    this.totalBytes,
    this.errorCode,
  });

  final String status;
  final int downloadedBytes;
  final int? totalBytes;
  final String? errorCode;

  bool get isActive =>
      status == 'queued' ||
      status == 'running' ||
      status == 'waitingForConnection';
  bool get isSucceeded => status == 'succeeded';
  bool get isInstalled => status == 'installed';
  bool get isInsufficientStorage => status == 'insufficientStorage';

  factory ModelDownloadSnapshot.fromMap(Map<Object?, Object?> map) {
    return ModelDownloadSnapshot(
      status: map['status'] as String? ?? 'failed',
      downloadedBytes: (map['downloadedBytes'] as num?)?.toInt() ?? 0,
      totalBytes: (map['totalBytes'] as num?)?.toInt(),
      errorCode: map['errorCode'] as String?,
    );
  }
}

abstract interface class ModelDownloadService {
  Future<ModelDownloadLocation> getLocation();

  Stream<ModelDownloadSnapshot> watch();

  Future<ModelDownloadSnapshot> start();
}

/// Android WorkManager bridge. The worker owns network I/O and survives
/// Flutter screen and process lifetimes.
class PlatformModelDownloadService implements ModelDownloadService {
  static const _methodChannel = MethodChannel('com.latentspace/model_download');
  static const _eventChannel = EventChannel(
    'com.latentspace/model_download_progress',
  );

  @override
  Future<ModelDownloadLocation> getLocation() async {
    try {
      final result = await _methodChannel.invokeMapMethod<Object?, Object?>(
        'getPaths',
      );
      if (result == null) throw const ModelDownloadException('storage');
      return ModelDownloadLocation.fromMap(result);
    } on PlatformException catch (error) {
      throw ModelDownloadException(_safeErrorCode(error.code));
    }
  }

  @override
  Stream<ModelDownloadSnapshot> watch() {
    return _eventChannel.receiveBroadcastStream().map((event) {
      if (event is Map) {
        return ModelDownloadSnapshot.fromMap(event.cast<Object?, Object?>());
      }
      return const ModelDownloadSnapshot(
        status: 'failed',
        errorCode: 'download',
      );
    });
  }

  @override
  Future<ModelDownloadSnapshot> start() async {
    try {
      final result = await _methodChannel.invokeMapMethod<Object?, Object?>(
        'startDownload',
      );
      if (result == null) throw const ModelDownloadException('download');
      return ModelDownloadSnapshot.fromMap(result);
    } on PlatformException catch (error) {
      throw ModelDownloadException(_safeErrorCode(error.code));
    }
  }

  String _safeErrorCode(String code) {
    return switch (code) {
      'storage' => 'storage',
      _ => 'download',
    };
  }
}

class ModelDownloadException implements Exception {
  const ModelDownloadException(this.code);

  final String code;
}
