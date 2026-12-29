import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/services/service_providers.dart';

/// Where an export is written before the user picks its place.
final exportFolderProvider = Provider<Future<Directory> Function()>(
  (ref) => getTemporaryDirectory,
);

enum ExportStatus { idle, running, saved, failed }

/// Exports the user's data, one export at a time.
class ExportController extends Notifier<ExportStatus> {
  @override
  ExportStatus build() => ExportStatus.idle;

  Future<void> run({required bool includePrivateMemories}) async {
    if (state == ExportStatus.running) return;
    state = ExportStatus.running;
    ExportStatus result;
    File? file;
    try {
      final export = await ref
          .read(exportServiceProvider)
          .export(includePrivateMemories: includePrivateMemories);
      final folder = await ref.read(exportFolderProvider)();
      file = File(p.join(folder.path, export.fileName));
      await file.writeAsString(export.json, flush: true);
      final saved = await ref
          .read(fileSaverProvider)
          .save(
            source: file,
            fileName: export.fileName,
            mimeType: 'application/json',
          );
      result = saved ? ExportStatus.saved : ExportStatus.idle;
    } catch (error, stackTrace) {
      debugPrint('Export failed: $error\n$stackTrace');
      result = ExportStatus.failed;
    } finally {
      // The readable copy must not stay behind in the app's cache.
      try {
        if (file != null && await file.exists()) await file.delete();
      } on FileSystemException catch (error) {
        debugPrint('Temporary export not deleted: $error');
      }
    }
    if (ref.mounted) state = result;
  }
}

final exportControllerProvider =
    NotifierProvider<ExportController, ExportStatus>(ExportController.new);
