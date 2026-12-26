import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'model_descriptor.dart';

class ModelDeviceProfile {
  const ModelDeviceProfile({
    required this.androidApiLevel,
    required this.totalPhysicalMemoryBytes,
    required this.availablePhysicalMemoryBytes,
    required this.isLowRamDevice,
  });

  factory ModelDeviceProfile.fromMap(Map<dynamic, dynamic> map) {
    final apiLevel = map['androidApiLevel'];
    final totalMemory = map['totalPhysicalMemoryBytes'];
    final availableMemory = map['availablePhysicalMemoryBytes'];
    final isLowRamDevice = map['isLowRamDevice'];
    if (apiLevel is! int ||
        totalMemory is! int ||
        availableMemory is! int ||
        isLowRamDevice is! bool ||
        apiLevel < 1 ||
        totalMemory <= 0 ||
        availableMemory < 0 ||
        availableMemory > totalMemory) {
      throw const FormatException('The Android device profile was invalid.');
    }
    return ModelDeviceProfile(
      androidApiLevel: apiLevel,
      totalPhysicalMemoryBytes: totalMemory,
      availablePhysicalMemoryBytes: availableMemory,
      isLowRamDevice: isLowRamDevice,
    );
  }

  final int androidApiLevel;
  final int totalPhysicalMemoryBytes;
  final int availablePhysicalMemoryBytes;
  final bool isLowRamDevice;
}

/// Progress event emitted during Storage Access Framework model file import.
class ModelImportProgress {
  final String status;
  final double progress;
  final String message;

  const ModelImportProgress({
    required this.status,
    required this.progress,
    required this.message,
  });

  factory ModelImportProgress.fromMap(Map<dynamic, dynamic> map) {
    return ModelImportProgress(
      status: map['status'] as String? ?? 'idle',
      progress: (map['progress'] as num?)?.toDouble() ?? 0.0,
      message: map['message'] as String? ?? '',
    );
  }
}

/// Service that coordinates model file selection and management in app storage.
///
/// Uses Android Storage Access Framework (SAF) via platform channels:
/// - Picks user-selected `.litertlm` file without ADB
/// - Streams bytes natively from `content://` URI to `context.filesDir` without
///   loading model data into Dart memory.
class ModelFileManager {
  static const _methodChannel = MethodChannel('com.latentspace/model_import');
  static const _eventChannel = EventChannel('com.latentspace/import_progress');

  /// Streams import progress events from the native Android copy operation.
  Stream<ModelImportProgress> get progressStream {
    return _eventChannel.receiveBroadcastStream().map((event) {
      if (event is Map) {
        return ModelImportProgress.fromMap(event);
      }
      return const ModelImportProgress(
        status: 'idle',
        progress: 0.0,
        message: '',
      );
    });
  }

  /// Launches the system file picker to import a `.litertlm` file.
  ///
  /// Returns a [ModelDescriptor] if a file was selected and copied, or `null` if cancelled.
  Future<ModelDescriptor?> pickAndImportModel() async {
    try {
      final dynamic result = await _methodChannel.invokeMethod(
        'pickAndImportModel',
      );
      if (result is Map) {
        final path = result['path'] as String? ?? '';
        final name = result['name'] as String? ?? 'model.litertlm';
        final canonicalId = path.isNotEmpty ? path : name;
        return ModelDescriptor(
          id: canonicalId,
          displayName: name,
          modelPath: path,
          includesMtpDrafter: false,
        );
      }
      return null;
    } on PlatformException {
      rethrow;
    }
  }

  /// Lists all `.litertlm` models currently residing in the app's internal storage.
  Future<List<ModelDescriptor>> listImportedModels() async {
    final dynamic result = await _methodChannel.invokeMethod(
      'listImportedModels',
    );
    if (result is! List) {
      throw const FormatException('The model listing response was invalid.');
    }
    return result.whereType<Map>().map((map) {
      final path = map['path'] as String? ?? '';
      final name = map['name'] as String? ?? 'Unknown Model';
      final canonicalId = path.isNotEmpty ? path : name;
      return ModelDescriptor(
        id: canonicalId,
        displayName: name,
        modelPath: path,
        includesMtpDrafter: false,
      );
    }).toList();
  }

  /// Returns free bytes in the shared app-private model directory.
  Future<int> getAvailableStorageBytes() async {
    final availableBytes = await _methodChannel.invokeMethod<num>(
      'getAvailableStorageBytes',
    );
    if (availableBytes == null || availableBytes < 0) {
      throw const FormatException(
        'The available model storage response was invalid.',
      );
    }
    return availableBytes.toInt();
  }

  /// Returns the shared app-private model directory used by imports and downloads.
  Future<String> getModelDirectoryPath() async {
    final path = await _methodChannel.invokeMethod<String>(
      'getModelDirectoryPath',
    );
    if (path == null || path.isEmpty || !p.isAbsolute(path)) {
      throw const FormatException('The model directory path was invalid.');
    }
    return path;
  }

  /// Reads Android API and physical-memory availability for model preflight.
  Future<ModelDeviceProfile> getDeviceProfile() async {
    final result = await _methodChannel.invokeMethod<dynamic>(
      'getDeviceProfile',
    );
    if (result is! Map) {
      throw const FormatException('The Android device profile was invalid.');
    }
    return ModelDeviceProfile.fromMap(result);
  }

  /// Deletes a model from the app's internal storage.
  Future<bool> deleteModel(String fileName) async {
    try {
      final dynamic result = await _methodChannel.invokeMethod('deleteModel', {
        'fileName': fileName,
      });
      return result == true;
    } on PlatformException {
      return false;
    }
  }
}
