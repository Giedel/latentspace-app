import 'dart:async';
import 'dart:io';

import 'package:latentspace/core/export/file_saver.dart';

/// Records what would be saved, without a platform dialog.
class FakeFileSaver implements FileSaver {
  final List<({File source, String fileName, String mimeType})> saved = [];

  /// The text of each saved source, read while it exists.
  final List<String> contents = [];

  /// Whether the user picks a place instead of cancelling.
  bool accepts = true;

  /// Whether to read the source, which must then exist.
  bool readsSource = false;

  Object? error;
  Completer<void>? gate;

  @override
  Future<bool> save({
    required File source,
    required String fileName,
    required String mimeType,
  }) async {
    saved.add((source: source, fileName: fileName, mimeType: mimeType));
    if (readsSource) contents.add(source.readAsStringSync());
    await gate?.future;
    if (error case final error?) throw error;
    return accepts;
  }
}
