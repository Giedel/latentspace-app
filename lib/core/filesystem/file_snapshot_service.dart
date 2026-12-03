import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../database/app_database.dart';
import '../database/daos/file_snapshot_dao.dart';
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
    final normalized = WorkspacePath.normalize(path);
    List<int> bytes;
    String? symlinkTarget;
    if (kind == 'symlink') {
      symlinkTarget = await fileSystem.readSymlink(normalized);
      bytes = utf8.encode(symlinkTarget);
    } else if (kind == 'directory') {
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
      case 'directory':
        await fileSystem.createDirectory(
          snapshot.originalPath,
          recursive: true,
        );
        break;
      case 'symlink':
        final target = utf8.decode(await storage.load(snapshot.snapshotPath));
        await fileSystem.createSymlink(snapshot.originalPath, target);
        break;
      case 'file':
      default:
        final bytes = await storage.load(snapshot.snapshotPath);
        final expected = snapshot.checksum;
        if (expected != null && _checksum(bytes) != expected) {
          throw FileSnapshotException(
            'Snapshot checksum mismatch: ${snapshot.id}',
          );
        }
        await fileSystem.writeBytes(
          snapshot.originalPath,
          bytes,
          createParents: true,
        );
        break;
    }
    await dao.markRestored(snapshot.id, _clock());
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

  String _checksum(List<int> bytes) {
    var hash = 0xcbf29ce484222325;
    for (final byte in bytes) {
      hash ^= byte;
      hash = (hash * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
    }
    return hash.toRadixString(16).padLeft(16, '0');
  }
}
