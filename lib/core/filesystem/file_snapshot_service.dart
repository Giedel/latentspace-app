import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../database/app_database.dart';
import '../database/daos/file_snapshot_dao.dart';
import 'file_system_entry.dart';
import 'sandbox_file_system.dart';
import 'snapshot_storage.dart';
import 'workspace_path.dart';

class FileSnapshotException implements Exception {
  const FileSnapshotException(this.message);

  final String message;

  @override
  String toString() => 'FileSnapshotException: $message';
}

/// Captures the original bytes of workspace files before they are changed and
/// restores them on demand.
///
/// Snapshots are stored outside the user workspace and recorded in
/// `file_snapshots` so a task can be rolled back later.
class FileSnapshotService {
  FileSnapshotService({
    required this.fileSystem,
    required this.storage,
    required this.dao,
    String Function()? idGenerator,
    DateTime Function()? clock,
    this.maxSnapshotBytes = 5 * 1024 * 1024,
  }) : _idGenerator = idGenerator ?? (() => const Uuid().v4()),
       _clock = clock ?? DateTime.now;

  final SandboxFileSystem fileSystem;
  final SnapshotStorage storage;
  final FileSnapshotDao dao;
  final String Function() _idGenerator;
  final DateTime Function() _clock;
  final int maxSnapshotBytes;

  Future<FileSnapshot> capture({
    required String taskId,
    required String path,
    String? workspaceId,
    String? toolCallId,
    String kind = 'file',
  }) async {
    if (kind != 'file' && kind != 'directory' && kind != 'symlink') {
      throw FileSnapshotException('Unknown snapshot kind: $kind');
    }
    final normalized = WorkspacePath.normalize(path);
    final List<int> bytes;
    if (kind == 'symlink') {
      bytes = utf8.encode(await _readSymlinkTarget(normalized));
    } else if (kind == 'directory') {
      await _verifyDirectory(normalized);
      bytes = const [];
    } else {
      bytes = await _readOriginal(normalized);
    }
    final id = _idGenerator();
    final snapshotPath = await storage.save(id, bytes);
    try {
      await dao.insertSnapshot(
        FileSnapshotsCompanion.insert(
          id: id,
          taskId: taskId,
          kind: Value(kind),
          toolCallId: Value(toolCallId),
          workspaceId: Value(workspaceId),
          originalPath: normalized,
          snapshotPath: snapshotPath,
          checksum: Value(_checksum(bytes)),
          createdAt: _clock(),
        ),
      );
    } catch (_) {
      await storage.delete(snapshotPath);
      rethrow;
    }
    final snapshot = await dao.findById(id);
    if (snapshot == null) {
      throw const FileSnapshotException('Snapshot row was not persisted');
    }
    return snapshot;
  }

  /// Restores a single snapshot and marks it as restored.
  Future<void> rollback(String snapshotId) async {
    final snapshot = await dao.findById(snapshotId);
    if (snapshot == null) {
      throw FileSnapshotException('Snapshot not found: $snapshotId');
    }
    if (snapshot.restoredAt != null) {
      throw FileSnapshotException('Snapshot already restored: $snapshotId');
    }
    await _restore(snapshot);
  }

  /// Restores every unrestored snapshot for [taskId], newest first so the
  /// oldest original content wins when a file was edited more than once.
  ///
  /// Returns the number of snapshots restored. A failure while restoring one
  /// snapshot does not prevent the remaining snapshots from being restored.
  Future<int> rollbackTask(String taskId) async {
    final snapshots = await dao.getUnrestoredForTask(taskId);
    var restored = 0;
    final failures = <FileSnapshotException>[];

    for (final snapshot in snapshots.reversed) {
      try {
        await _restore(snapshot);
        restored++;
      } on FileSnapshotException catch (error) {
        failures.add(error);
      } on Exception catch (error) {
        failures.add(FileSnapshotException(error.toString()));
      }
    }

    if (failures.isNotEmpty) {
      throw FileSnapshotException(
        'Rollback partially failed: ${failures.map((error) => error.message).join(', ')}',
      );
    }
    return restored;
  }

  Future<void> _restore(FileSnapshot snapshot) async {
    switch (snapshot.kind) {
      case 'file':
        await _restoreFile(snapshot);
      case 'directory':
        await _restoreDirectory(snapshot);
      case 'symlink':
        await _restoreSymlink(snapshot);
      default:
        throw FileSnapshotException(
          'Unknown snapshot kind "${snapshot.kind}" for ${snapshot.id}',
        );
    }
    await dao.markRestored(snapshot.id, _clock());
  }

  /// Restores original bytes, replacing a symbolic link at the target path
  /// (removing only the link) and refusing to write over a directory.
  Future<void> _restoreFile(FileSnapshot snapshot) async {
    final bytes = await storage.load(snapshot.snapshotPath);
    _verifyChecksum(snapshot, bytes);
    final current = await _currentEntry(snapshot.originalPath);
    if (current != null) {
      if (current.isSymlink) {
        await fileSystem.delete(snapshot.originalPath);
      } else if (current.isDirectory) {
        throw FileSnapshotException(
          'Cannot restore the file "${snapshot.originalPath}" over a directory',
        );
      }
    }
    await fileSystem.writeBytes(
      snapshot.originalPath,
      bytes,
      createParents: true,
    );
  }

  /// Restores a directory, replacing a symbolic link that took its place.
  ///
  /// An existing directory is left untouched: newest-first ordering already
  /// restored its contents, so recreating it would not clear anything.
  Future<void> _restoreDirectory(FileSnapshot snapshot) async {
    final current = await _currentEntry(snapshot.originalPath);
    if (current != null) {
      if (current.isSymlink) {
        await fileSystem.delete(snapshot.originalPath);
      } else if (current.isDirectory) {
        return;
      } else {
        throw FileSnapshotException(
          'Cannot restore the directory "${snapshot.originalPath}" over a file',
        );
      }
    }
    await fileSystem.createDirectory(snapshot.originalPath, recursive: true);
  }

  /// Restores a symbolic link with its raw stored target, so links that are
  /// broken or point outside the workspace come back exactly as they were.
  ///
  /// Any entry that replaced the link is removed first and missing parent
  /// directories are created, because newest-first ordering restores nested
  /// links before the directories that used to contain them.
  Future<void> _restoreSymlink(FileSnapshot snapshot) async {
    final bytes = await storage.load(snapshot.snapshotPath);
    _verifyChecksum(snapshot, bytes);
    final target = utf8.decode(bytes);
    final current = await _currentEntry(snapshot.originalPath);
    if (current != null) {
      await fileSystem.delete(snapshot.originalPath, recursive: true);
    }
    await fileSystem.createDirectory(
      p.posix.dirname(snapshot.originalPath),
      recursive: true,
    );
    await fileSystem.createSymlink(snapshot.originalPath, target);
  }

  /// Entry at [path], or null when nothing exists there.
  ///
  /// Unsafe paths propagate so a malicious snapshot row can never resolve
  /// outside the workspace.
  Future<FileSystemEntry?> _currentEntry(String path) async {
    try {
      return await fileSystem.stat(path);
    } on SandboxFileSystemException {
      return null;
    }
  }

  void _verifyChecksum(FileSnapshot snapshot, List<int> bytes) {
    final expected = snapshot.checksum;
    if (expected != null && _checksum(bytes) != expected) {
      throw FileSnapshotException(
        'Snapshot checksum mismatch: ${snapshot.id}',
      );
    }
  }

  Future<List<int>> _readOriginal(String normalizedPath) async {
    try {
      return await fileSystem.readBytes(
        normalizedPath,
        maxBytes: maxSnapshotBytes,
      );
    } on SandboxFileSystemException catch (error) {
      throw FileSnapshotException(
        'Cannot snapshot "$normalizedPath": ${error.message}',
      );
    }
  }

  Future<String> _readSymlinkTarget(String normalizedPath) async {
    try {
      return await fileSystem.readSymlink(normalizedPath);
    } on SandboxFileSystemException catch (error) {
      throw FileSnapshotException(
        'Cannot snapshot "$normalizedPath": ${error.message}',
      );
    }
  }

  Future<void> _verifyDirectory(String normalizedPath) async {
    final FileSystemEntry entry;
    try {
      entry = await fileSystem.stat(normalizedPath);
    } on SandboxFileSystemException catch (error) {
      throw FileSnapshotException(
        'Cannot snapshot "$normalizedPath": ${error.message}',
      );
    }
    if (!entry.isDirectory) {
      throw FileSnapshotException(
        'Cannot snapshot "$normalizedPath": not a directory',
      );
    }
  }

  String _checksum(List<int> bytes) {
    var hash = 0xcbf29ce484222325;
    for (final byte in bytes) {
      hash ^= byte;
      hash = (hash * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
    }
    // Dart ints are signed, so a 64-bit hash with the top bit set renders as
    // a negative number from toRadixString. Format both halves unsigned so
    // every checksum is exactly 16 lowercase hex digits.
    final high = (hash >> 32) & 0xffffffff;
    final low = hash & 0xffffffff;
    return '${high.toRadixString(16).padLeft(8, '0')}'
        '${low.toRadixString(16).padLeft(8, '0')}';
  }
}
