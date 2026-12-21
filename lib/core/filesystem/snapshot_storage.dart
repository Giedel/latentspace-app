import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

class SnapshotStorageException implements Exception {
  const SnapshotStorageException(this.message);

  final String message;

  @override
  String toString() => 'SnapshotStorageException: $message';
}

/// Approved location of the snapshot store.
///
/// [directory] is the configured path. [canonicalPath] is its resolved,
/// approved location, or null when that location cannot be confirmed safely.
class SnapshotStorageRoot {
  const SnapshotStorageRoot({required this.directory, this.canonicalPath});

  final Directory directory;
  final String? canonicalPath;

  bool get isConfirmable => canonicalPath != null;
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

  /// Whether a snapshot exists at [locator].
  ///
  /// Cleanup uses this to verify a deletion really happened instead of
  /// counting a file another cleanup already removed.
  Future<bool> exists(String locator);

  Future<void> delete(String locator);
}

class DirectorySnapshotStorage implements SnapshotStorage {
  DirectorySnapshotStorage._(this._canonicalDirectory);

  final String _canonicalDirectory;

  /// Canonical root pinned when this storage was opened.
  String get canonicalRoot => _canonicalDirectory;

  static Future<DirectorySnapshotStorage> open(
    Directory directory, {
    String? expectedCanonicalRoot,
  }) async {
    // Inspect the final component before creating anything: an existing link
    // or non-directory must never be followed or created through.
    final beforeType = await FileSystemEntity.type(
      directory.path,
      followLinks: false,
    );
    if (beforeType != FileSystemEntityType.notFound &&
        beforeType != FileSystemEntityType.directory) {
      throw const SnapshotStorageException(
        'Snapshot storage root must be a real directory',
      );
    }
    await directory.create(recursive: true);
    final type = await FileSystemEntity.type(
      directory.path,
      followLinks: false,
    );
    if (type != FileSystemEntityType.directory) {
      throw const SnapshotStorageException(
        'Snapshot storage root must be a real directory',
      );
    }
    final canonical = await directory.resolveSymbolicLinks();
    if (expectedCanonicalRoot != null &&
        !p.equals(canonical, expectedCanonicalRoot)) {
      throw const SnapshotStorageException(
        'Snapshot storage root does not match the approved location',
      );
    }
    return DirectorySnapshotStorage._(canonical);
  }

  @override
  Future<String> save(String snapshotId, List<int> bytes) async {
    _validateSnapshotId(snapshotId);
    final file = File(p.join(_canonicalDirectory, snapshotId));
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type == FileSystemEntityType.link) {
      throw const SnapshotStorageException(
        'Refusing to write through a symbolic link in the snapshot directory',
      );
    }
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  @override
  Future<Uint8List> load(String locator) async {
    await _validateLocator(locator);
    final file = File(locator);
    if (!await file.exists()) {
      throw SnapshotStorageException('Snapshot file not found: $locator');
    }
    return file.readAsBytes();
  }

  @override
  Future<bool> exists(String locator) async {
    await _validateLocator(locator);
    return File(locator).exists();
  }

  @override
  Future<void> delete(String locator) async {
    await _validateLocator(locator);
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

  /// Lexical checks: [locator] must be an absolute path inside the snapshot
  /// directory.
  void _validateLocatorSyntax(String locator) {
    if (!p.isAbsolute(locator) || !p.isWithin(_canonicalDirectory, locator)) {
      throw const SnapshotStorageException(
        'Snapshot locator is outside the snapshot directory',
      );
    }
  }

  /// Full checks: lexical containment plus resolution of the nearest existing
  /// ancestor, so a planted symbolic link can never redirect a read or an
  /// unlink outside the snapshot directory.
  ///
  /// When nothing exists at [locator] yet the walk ends at the snapshot
  /// directory itself and the caller decides what a missing file means.
  Future<void> _validateLocator(String locator) async {
    _validateLocatorSyntax(locator);
    var probe = locator;
    while (true) {
      final type = await FileSystemEntity.type(probe, followLinks: false);
      if (type != FileSystemEntityType.notFound) {
        final String resolved;
        try {
          resolved = await File(probe).resolveSymbolicLinks();
        } on FileSystemException {
          throw const SnapshotStorageException(
            'Broken symbolic link in snapshot locator',
          );
        }
        if (!p.equals(_canonicalDirectory, resolved) &&
            !p.isWithin(_canonicalDirectory, resolved)) {
          throw const SnapshotStorageException(
            'Snapshot locator is outside the snapshot directory',
          );
        }
        return;
      }
      final parent = p.dirname(probe);
      if (parent == probe) {
        return;
      }
      probe = parent;
    }
  }
}
