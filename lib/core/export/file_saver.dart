import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

/// Saves a copy of a file where the user chooses, outside the app.
abstract interface class FileSaver {
  /// Asks for a place and writes [source] there under [fileName].
  ///
  /// Returns false when the user cancels. Throws when writing fails.
  Future<bool> save({
    required File source,
    required String fileName,
    required String mimeType,
  });
}

/// Uses the save dialog of the platform.
class PickerFileSaver implements FileSaver {
  const PickerFileSaver();

  @override
  Future<bool> save({
    required File source,
    required String fileName,
    required String mimeType,
  }) async {
    // Streaming keeps a large backup out of memory where the platform can.
    if (FilePicker.supportsSaveFileFromStream) {
      final saved = await FilePicker.saveFileFromStream(
        fileName: fileName,
        data: source.openRead().map(Uint8List.fromList),
        mimeType: mimeType,
      );
      return saved != null;
    }
    final saved = await FilePicker.saveFile(
      fileName: fileName,
      bytes: await source.readAsBytes(),
      mimeType: mimeType,
    );
    return saved != null;
  }
}
