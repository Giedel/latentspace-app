import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

/// A file outside the app that the user picked.
class ChosenFile {
  const ChosenFile({required this.name, required this.content});

  final String name;

  /// The bytes, readable once.
  final Stream<List<int>> content;
}

/// Lets the user pick one file from outside the app.
abstract interface class FileChooser {
  /// Asks for a file and hands it to [use]. It is not available afterwards.
  ///
  /// Returns null when the user cancels.
  Future<T?> choose<T extends Object>(Future<T> Function(ChosenFile file) use);
}

/// Uses the open dialog of the platform.
class PickerFileChooser implements FileChooser {
  const PickerFileChooser();

  @override
  Future<T?> choose<T extends Object>(
    Future<T> Function(ChosenFile file) use,
  ) async {
    try {
      final picked = await FilePicker.pickFile();
      if (picked == null) return null;
      return await use(
        ChosenFile(name: picked.name, content: picked.readAsByteStream()),
      );
    } finally {
      await _clearCopies();
    }
  }

  /// Android and iOS copy a picked file into the cache of the app, which would
  /// leave a second copy of personal data there.
  Future<void> _clearCopies() async {
    try {
      await FilePicker.clearTemporaryFiles();
    } catch (error) {
      debugPrint('Picked file copy not cleared: $error');
    }
  }
}
