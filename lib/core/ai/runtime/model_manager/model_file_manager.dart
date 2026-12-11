import 'package:flutter/services.dart';

import 'model_descriptor.dart';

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
    try {
      final dynamic result = await _methodChannel.invokeMethod(
        'listImportedModels',
      );
      if (result is List) {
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
      return [];
    } on PlatformException {
      return [];
    }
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
