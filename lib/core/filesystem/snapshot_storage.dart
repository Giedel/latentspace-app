import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

class SnapshotStorageException implements Exception {
  const SnapshotStorageException(this.message);

  final String message;

  @override
  String toString() => 'SnapshotStorageException: $message';
}

/// Stores raw snapshot bytes outside the user workspace.
///
/// The directory backend is used for development/tests and app-private storage
/// on Android. The interface allows an alternative store later without changing
/// the snapshot service.
abstract interface class SnapshotStorage {
  /// Saves [bytes] under [snapshotId] and returns an opaque locator to persist
  /// in the database.
  Future<String> save(String snapshotId, List<int> bytes);

  Future<Uint8List> load(String locator);

  Future<void> delete(String locator);
}

class DirectorySnapshotStorage implements SnapshotStorage {
  DirectorySnapshotStorage._(this._canonicalDirectory);

  final String _canonicalDirectory;

  static Future<DirectorySnapshotStorage> open(Directory directory) async {
    await directory.create(recursive: true);
    final canonical = await directory.resolveSymbolicLinks();
    return DirectorySnapshotStorage._(canonical);
  }

  @override
  Future<String> save(String snapshotId, List<int> bytes) async {
    _validateSnapshotId(snapshotId);
    final file = File(p.join(_canonicalDirectory, snapshotId));
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  @override
  Future<Uint8List> load(String locator) async {
    _validateLocator(locator);
    final file = File(locator);
    if (!await file.exists()) {
      throw SnapshotStorageException('Snapshot file not found: $locator');
    }
    return file.readAsBytes();
  }

  @override
  Future<void> delete(String locator) async {
    _validateLocator(locator);
    final file = File(locator);
    if (await file.exists()) {
      await file.delete();
    }
  }

  void _validateSnapshotId(String snapshotId) {
    if (snapshotId.isEmpty ||
        snapshotId == '.' ||
        snapshotId == '..' ||
        snapshotId.contains('/') ||
        snapshotId.contains('\\')) {
      throw const SnapshotStorageException('Invalid snapshot id');
    }
  }

  void _validateLocator(String locator) {
    if (!p.isAbsolute(locator) ||
        !p.isWithin(_canonicalDirectory, locator)) {
      throw const SnapshotStorageException(
        'Snapshot locator is outside the snapshot directory',
      );
    }
  }
}
