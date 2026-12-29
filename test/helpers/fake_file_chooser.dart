import 'package:latentspace/core/export/file_chooser.dart';

/// Picks [file] without a platform dialog, or cancels when it is null.
class FakeFileChooser implements FileChooser {
  ChosenFile? file = const ChosenFile(
    name: 'latentspace-20250304-120000000Z.sqlite',
    content: Stream.empty(),
  );
  int calls = 0;

  @override
  Future<T?> choose<T extends Object>(
    Future<T> Function(ChosenFile file) use,
  ) async {
    calls++;
    final picked = file;
    return picked == null ? null : use(picked);
  }
}
