import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../database/app_database.dart';
import '../database/daos/domain_action_journal_dao.dart';
import '../ai/agent/agent_status.dart';
import 'file_snapshot_service.dart';
import 'filesystem_action_state.dart';
import 'fnv1a_checksum.dart';
import 'sandbox_file_system.dart';
import 'workspace_path.dart';

/// One journaled filesystem action: the durable intent written before the
/// mutation and the record used to verify it afterwards.
class FilesystemActionRecord {
  const FilesystemActionRecord({
    required this.entryId,
    required this.taskId,
    required this.action,
    required this.targetPath,
    required this.prior,
    required this.expected,
    required this.affectedFiles,
  });

  final String entryId;
  final String taskId;
  final String action;
  final String targetPath;
  final FilesystemPriorManifest prior;
  final FilesystemExpectedManifest expected;

  /// Number of files and symbolic links captured, matching the tool results.
  final int affectedFiles;
}

/// What one call did to the workspace, compared with what it recorded first.
enum FilesystemCallState {
  /// Every path is as the call wanted it.
  made,

  /// Every path is as it was before the call.
  unchanged,

  /// Neither, for example after a partly finished move.
  unclear,
}

class _PriorEntry {
  const _PriorEntry({required this.path, required this.state, this.snapshotId});

  final String path;
  final FilesystemEntryState state;
  final String? snapshotId;
}

/// Journals filesystem mutations before they happen so a cancelled task can be
/// reversed safely.
///
/// Every recorded action becomes one `pending` entry in the domain action
/// journal. The prior manifest names the snapshot that holds each existing
/// path's original bytes; the expected manifest records the post-action state
/// computed *before* the mutation, so a crash can never leave a mutation
/// without a recorded expectation.
class FilesystemActionJournal {
  FilesystemActionJournal({
    required SandboxFileSystem fileSystem,
    required FileSnapshotService snapshots,
    required DomainActionJournalDao journal,
    required this.workspaceId,
    Uuid? uuid,
    DateTime Function()? clock,
    this.maxBytes = 5 * 1024 * 1024,
  }) : _fileSystem = fileSystem, // ignore: prefer_initializing_formals
       _snapshots = snapshots, // ignore: prefer_initializing_formals
       _journal = journal, // ignore: prefer_initializing_formals
       _uuid = uuid ?? const Uuid(),
       _clock = clock ?? DateTime.now;

  final SandboxFileSystem _fileSystem;
  final FileSnapshotService _snapshots;
  final DomainActionJournalDao _journal;
  final String workspaceId;
  final Uuid _uuid;
  final DateTime Function() _clock;

  /// Verification and capture limit for one file, matching the snapshot cap.
  final int maxBytes;

  Future<FilesystemActionRecord> recordWrite({
    required String taskId,
    String? toolCallId,
    required String path,
    required String content,
    bool createParents = false,
  }) async {
    final normalized = WorkspacePath.normalize(path);
    final priorEntries = <_PriorEntry>[];
    final parents = <String>[];
    try {
      if (await _fileSystem.exists(normalized)) {
        final entry = await _fileSystem.stat(normalized);
        if (entry.isDirectory) {
          throw const FilesystemActionException(
            'Cannot record a write over a directory',
          );
        }
        if (entry.isSymlink) {
          throw const FilesystemActionException(
            'Cannot record a write through a symbolic link',
          );
        }
        priorEntries.add(await _captureEntry(taskId, toolCallId, normalized));
      } else {
        priorEntries.add(_missing(normalized));
      }
      parents.addAll(await _missingChain(p.posix.dirname(normalized)));
      if (parents.isNotEmpty && !createParents) {
        throw const FilesystemActionException(
          'Parent directory does not exist',
        );
      }
      for (final parent in parents) {
        priorEntries.add(_missing(parent));
      }
    } catch (_) {
      await _discardEntries(priorEntries);
      rethrow;
    }

    final contentBytes = utf8.encode(content);
    return _record(
      taskId: taskId,
      toolCallId: toolCallId,
      action: 'write',
      targetPath: normalized,
      priorEntries: priorEntries,
      expectedStates: {
        for (final parent in parents)
          parent: const FilesystemEntryState(
            kind: FilesystemEntryKind.directory,
          ),
        normalized: FilesystemEntryState(
          kind: FilesystemEntryKind.file,
          checksum: Fnv1aChecksum.ofBytes(contentBytes),
          sizeBytes: contentBytes.length,
        ),
      },
      affectedFiles: 0,
    );
  }

  Future<FilesystemActionRecord> recordEdit({
    required String taskId,
    String? toolCallId,
    required String path,
    required String updatedContent,
  }) async {
    final normalized = WorkspacePath.normalize(path);
    final priorEntries = <_PriorEntry>[];
    try {
      if (!await _fileSystem.exists(normalized)) {
        throw const FilesystemActionException('File does not exist');
      }
      final entry = await _fileSystem.stat(normalized);
      if (!entry.isFile) {
        throw const FilesystemActionException('Path is not a regular file');
      }
      priorEntries.add(await _captureEntry(taskId, toolCallId, normalized));
    } catch (_) {
      await _discardEntries(priorEntries);
      rethrow;
    }

    final updatedBytes = utf8.encode(updatedContent);
    return _record(
      taskId: taskId,
      toolCallId: toolCallId,
      action: 'edit',
      targetPath: normalized,
      priorEntries: priorEntries,
      expectedStates: {
        normalized: FilesystemEntryState(
          kind: FilesystemEntryKind.file,
          checksum: Fnv1aChecksum.ofBytes(updatedBytes),
          sizeBytes: updatedBytes.length,
        ),
      },
      affectedFiles: 1,
    );
  }

  Future<FilesystemActionRecord> recordMove({
    required String taskId,
    String? toolCallId,
    required String source,
    required String destination,
    required bool overwrite,
    required bool createParents,
  }) async {
    final sourcePath = WorkspacePath.normalize(source);
    final destinationPath = WorkspacePath.normalize(destination);
    if (sourcePath == destinationPath) {
      throw const FilesystemActionException(
        'Source and destination are the same path',
      );
    }
    if (sourcePath == WorkspacePath.root ||
        destinationPath == WorkspacePath.root) {
      throw const FilesystemActionException('Cannot move the workspace root');
    }
    final sourceEntry = await _fileSystem.stat(sourcePath);
    if (sourceEntry.isSymlink) {
      throw const FilesystemActionException(
        'Cannot record a move of a symbolic link',
      );
    }
    if (sourceEntry.isDirectory &&
        WorkspacePath.isWithin(sourcePath, destinationPath)) {
      throw const FilesystemActionException(
        'Cannot move a directory inside itself',
      );
    }
    final destinationExists = await _fileSystem.exists(destinationPath);
    if (destinationExists) {
      final destinationEntry = await _fileSystem.stat(destinationPath);
      if (destinationEntry.isDirectory) {
        throw const FilesystemActionException(
          'Cannot move over an existing directory',
        );
      }
      if (destinationEntry.isSymlink) {
        throw const FilesystemActionException(
          'Cannot move onto a symbolic link',
        );
      }
      if (!overwrite) {
        throw const FilesystemActionException('Destination already exists');
      }
    }

    final priorEntries = <_PriorEntry>[];
    final sourceEntries = <_PriorEntry>[];
    final parents = <String>[];
    try {
      await _captureTreeInto(
        sourceEntries,
        taskId: taskId,
        toolCallId: toolCallId,
        path: sourcePath,
      );
      priorEntries.addAll(sourceEntries);
      if (destinationExists) {
        priorEntries.add(
          await _captureEntry(taskId, toolCallId, destinationPath),
        );
      }
      parents.addAll(await _missingChain(p.posix.dirname(destinationPath)));
      if (parents.isNotEmpty && !createParents) {
        throw const FilesystemActionException(
          'Parent directory does not exist',
        );
      }
      for (final parent in parents) {
        priorEntries.add(_missing(parent));
      }
    } catch (_) {
      await _discardEntries(priorEntries);
      await _discardEntries(sourceEntries);
      rethrow;
    }

    final expected = <String, FilesystemEntryState>{
      for (final parent in parents)
        parent: const FilesystemEntryState(kind: FilesystemEntryKind.directory),
    };
    for (final entry in sourceEntries) {
      expected[entry.path] = const FilesystemEntryState.missing();
      final mapped = entry.path == sourcePath
          ? destinationPath
          : WorkspacePath.join(
              destinationPath,
              p.posix.relative(entry.path, from: sourcePath),
            );
      expected[mapped] = entry.state;
      if (!priorEntries.any((prior) => prior.path == mapped)) {
        priorEntries.add(_missing(mapped));
      }
    }

    return _record(
      taskId: taskId,
      toolCallId: toolCallId,
      action: 'move',
      targetPath: sourcePath,
      priorEntries: priorEntries,
      expectedStates: expected,
      affectedFiles: sourceEntries
          .where(
            (entry) =>
                entry.state.kind == FilesystemEntryKind.file ||
                entry.state.kind == FilesystemEntryKind.symlink,
          )
          .length,
    );
  }

  Future<FilesystemActionRecord> recordCopy({
    required String taskId,
    String? toolCallId,
    required String source,
    required String destination,
    required bool overwrite,
    required bool createParents,
  }) async {
    final sourcePath = WorkspacePath.normalize(source);
    final destinationPath = WorkspacePath.normalize(destination);
    if (sourcePath == destinationPath) {
      throw const FilesystemActionException(
        'Source and destination are the same path',
      );
    }
    if (sourcePath == WorkspacePath.root ||
        destinationPath == WorkspacePath.root) {
      throw const FilesystemActionException('Cannot copy the workspace root');
    }
    final sourceEntry = await _fileSystem.stat(sourcePath);
    if (!sourceEntry.isFile) {
      throw const FilesystemActionException('Only files can be copied');
    }
    final destinationExists = await _fileSystem.exists(destinationPath);
    if (destinationExists) {
      final destinationEntry = await _fileSystem.stat(destinationPath);
      if (destinationEntry.isDirectory) {
        throw const FilesystemActionException(
          'Cannot copy over an existing directory',
        );
      }
      if (destinationEntry.isSymlink) {
        throw const FilesystemActionException(
          'Cannot copy onto a symbolic link',
        );
      }
      if (!overwrite) {
        throw const FilesystemActionException('Destination already exists');
      }
    }
    final sourceBytes = await _fileSystem.readBytes(
      sourcePath,
      maxBytes: maxBytes,
    );

    final priorEntries = <_PriorEntry>[];
    final parents = <String>[];
    try {
      if (destinationExists) {
        priorEntries.add(
          await _captureEntry(taskId, toolCallId, destinationPath),
        );
      } else {
        priorEntries.add(_missing(destinationPath));
      }
      parents.addAll(await _missingChain(p.posix.dirname(destinationPath)));
      if (parents.isNotEmpty && !createParents) {
        throw const FilesystemActionException(
          'Parent directory does not exist',
        );
      }
      for (final parent in parents) {
        priorEntries.add(_missing(parent));
      }
    } catch (_) {
      await _discardEntries(priorEntries);
      rethrow;
    }

    return _record(
      taskId: taskId,
      toolCallId: toolCallId,
      action: 'copy',
      targetPath: destinationPath,
      priorEntries: priorEntries,
      expectedStates: {
        for (final parent in parents)
          parent: const FilesystemEntryState(
            kind: FilesystemEntryKind.directory,
          ),
        destinationPath: FilesystemEntryState(
          kind: FilesystemEntryKind.file,
          checksum: Fnv1aChecksum.ofBytes(sourceBytes),
          sizeBytes: sourceBytes.length,
        ),
      },
      affectedFiles: destinationExists ? 1 : 0,
    );
  }

  /// Records directories that [path] creation would create.
  ///
  /// Returns null when the directory already exists, so a no-op never leaves a
  /// journal entry behind.
  Future<FilesystemActionRecord?> recordCreateDirectory({
    required String taskId,
    String? toolCallId,
    required String path,
  }) async {
    final normalized = WorkspacePath.normalize(path);
    if (await _fileSystem.exists(normalized)) {
      final entry = await _fileSystem.stat(normalized);
      if (entry.isDirectory) return null;
      throw const FilesystemActionException(
        'A file already exists at the directory path',
      );
    }
    final chain = await _missingChain(normalized);
    final priorEntries = [
      for (final missingPath in chain) _missing(missingPath),
    ];
    return _record(
      taskId: taskId,
      toolCallId: toolCallId,
      action: 'mkdir',
      targetPath: normalized,
      priorEntries: priorEntries,
      expectedStates: {
        for (final missingPath in chain)
          missingPath: const FilesystemEntryState(
            kind: FilesystemEntryKind.directory,
          ),
      },
      affectedFiles: 0,
    );
  }

  Future<FilesystemActionRecord> recordDelete({
    required String taskId,
    String? toolCallId,
    required String path,
    required bool recursive,
  }) async {
    final normalized = WorkspacePath.normalize(path);
    if (normalized == WorkspacePath.root) {
      throw const FilesystemActionException('Cannot delete the workspace root');
    }
    final priorEntries = <_PriorEntry>[];
    try {
      if (!await _fileSystem.exists(normalized)) {
        throw const FilesystemActionException('Path does not exist');
      }
      await _captureTreeInto(
        priorEntries,
        taskId: taskId,
        toolCallId: toolCallId,
        path: normalized,
      );
    } catch (_) {
      await _discardEntries(priorEntries);
      rethrow;
    }

    return _record(
      taskId: taskId,
      toolCallId: toolCallId,
      action: 'delete',
      targetPath: normalized,
      priorEntries: priorEntries,
      expectedStates: {
        for (final entry in priorEntries)
          entry.path: const FilesystemEntryState.missing(),
      },
      affectedFiles: priorEntries
          .where(
            (entry) =>
                entry.state.kind == FilesystemEntryKind.file ||
                entry.state.kind == FilesystemEntryKind.symlink,
          )
          .length,
    );
  }

  /// Whether the workspace still matches the recorded expected state.
  ///
  /// A file above [maxBytes] or an unreadable path is reported as a mismatch,
  /// never as a match.
  Future<bool> verify(FilesystemActionRecord record) async {
    final probe = FilesystemStateProbe(_fileSystem, maxBytes: maxBytes);
    try {
      for (final entry in record.expected.paths) {
        final current = await probe.read(entry.path);
        if (current != entry.state) return false;
      }
    } on SandboxFileSystemException {
      return false;
    }
    return true;
  }

  /// What the call [toolCallId] of [taskId] did to the workspace.
  ///
  /// A mutation is recorded before it happens, so a call without an entry
  /// changed nothing. Throws when a recorded path cannot be read.
  Future<FilesystemCallState> stateOfCall({
    required String taskId,
    required String toolCallId,
  }) async {
    final entry = (await _journal.getForTask(taskId))
        .where((entry) => entry.toolCallId == toolCallId)
        .firstOrNull;
    final priorJson = entry?.priorStateJson;
    if (entry == null) return FilesystemCallState.unchanged;
    if (priorJson == null) return FilesystemCallState.unclear;
    final prior = FilesystemPriorManifest.decode(priorJson);
    final expected = FilesystemExpectedManifest.decode(entry.expectedStateJson);
    final probe = FilesystemStateProbe(_fileSystem, maxBytes: maxBytes);
    var isMade = true;
    var isUnchanged = true;
    for (final path in expected.paths) {
      final current = await probe.read(path.path);
      isMade = isMade && current == path.state;
      isUnchanged =
          isUnchanged &&
          prior.paths.any(
            (before) => before.path == path.path && before.state == current,
          );
    }
    if (isMade) return FilesystemCallState.made;
    return isUnchanged
        ? FilesystemCallState.unchanged
        : FilesystemCallState.unclear;
  }

  /// Marks [record] unresolved after its mutation failed or could not be
  /// verified.
  ///
  /// A failed entry is preserved for recovery and blocks its task from being
  /// deleted or closed out. Only the owning task's pending entry is changed.
  Future<void> markUnresolved(
    FilesystemActionRecord record, {
    required String details,
  }) async {
    final current = await _journal.findById(record.entryId);
    if (current == null ||
        current.taskId != record.taskId ||
        current.status != JournalEntryStatus.pending) {
      return;
    }
    await _journal.updateStatus(
      record.entryId,
      status: JournalEntryStatus.failed,
      errorDetails: details,
    );
  }

  Future<FilesystemActionRecord> _record({
    required String taskId,
    required String? toolCallId,
    required String action,
    required String targetPath,
    required List<_PriorEntry> priorEntries,
    required Map<String, FilesystemEntryState> expectedStates,
    required int affectedFiles,
  }) async {
    final priorByPath = <String, _PriorEntry>{};
    for (final entry in priorEntries) {
      if (priorByPath.containsKey(entry.path)) {
        throw const FilesystemActionException('Duplicate recorded path');
      }
      priorByPath[entry.path] = entry;
    }
    if (priorByPath.length != expectedStates.length ||
        !priorByPath.keys.toSet().containsAll(expectedStates.keys)) {
      throw const FilesystemActionException(
        'Recorded states do not describe the same paths',
      );
    }
    final prior = FilesystemPriorManifest(
      workspaceId: workspaceId,
      paths: [
        for (final entry in priorByPath.values)
          FilesystemPriorPath(
            path: entry.path,
            state: entry.state,
            snapshotId: entry.snapshotId,
          ),
      ],
    );
    final expected = FilesystemExpectedManifest(
      workspaceId: workspaceId,
      paths: [
        for (final entry in expectedStates.entries)
          FilesystemExpectedPath(path: entry.key, state: entry.value),
      ],
    );
    final id = _uuid.v4();
    final now = _clock();
    try {
      await _journal.insertEntry(
        DomainActionJournalCompanion.insert(
          id: id,
          taskId: taskId,
          toolCallId: Value(toolCallId),
          domain: FilesystemActionManifest.domainName,
          action: action,
          targetId: targetPath,
          priorStateJson: Value(prior.encode()),
          expectedStateJson: expected.encode(),
          createdAt: now,
          updatedAt: now,
        ),
      );
    } catch (_) {
      await _discardEntries(priorEntries);
      rethrow;
    }
    return FilesystemActionRecord(
      entryId: id,
      taskId: taskId,
      action: action,
      targetPath: targetPath,
      prior: prior,
      expected: expected,
      affectedFiles: affectedFiles,
    );
  }

  _PriorEntry _missing(String path) =>
      _PriorEntry(path: path, state: const FilesystemEntryState.missing());

  Future<_PriorEntry> _captureEntry(
    String taskId,
    String? toolCallId,
    String path,
  ) async {
    final entry = await _fileSystem.stat(path);
    if (entry.isSymlink) {
      final snapshot = await _snapshots.capture(
        taskId: taskId,
        path: path,
        workspaceId: workspaceId,
        toolCallId: toolCallId,
        kind: 'symlink',
      );
      return _PriorEntry(
        path: path,
        state: FilesystemEntryState(
          kind: FilesystemEntryKind.symlink,
          checksum: snapshot.checksum,
        ),
        snapshotId: snapshot.id,
      );
    }
    if (entry.isDirectory) {
      final snapshot = await _snapshots.capture(
        taskId: taskId,
        path: path,
        workspaceId: workspaceId,
        toolCallId: toolCallId,
        kind: 'directory',
      );
      return _PriorEntry(
        path: path,
        state: const FilesystemEntryState(kind: FilesystemEntryKind.directory),
        snapshotId: snapshot.id,
      );
    }
    final snapshot = await _snapshots.capture(
      taskId: taskId,
      path: path,
      workspaceId: workspaceId,
      toolCallId: toolCallId,
    );
    return _PriorEntry(
      path: path,
      state: FilesystemEntryState(
        kind: FilesystemEntryKind.file,
        checksum: snapshot.checksum,
        sizeBytes: entry.sizeBytes,
      ),
      snapshotId: snapshot.id,
    );
  }

  Future<void> _captureTreeInto(
    List<_PriorEntry> entries, {
    required String taskId,
    required String? toolCallId,
    required String path,
  }) async {
    final root = await _fileSystem.stat(path);
    entries.add(await _captureEntry(taskId, toolCallId, path));
    if (!root.isDirectory) return;
    final children = await _fileSystem.list(
      path,
      recursive: true,
      includeSymlinks: true,
    );
    for (final child in children) {
      entries.add(await _captureEntry(taskId, toolCallId, child.relativePath));
    }
  }

  /// Missing path components of [path], shallowest first.
  ///
  /// Throws when the first existing ancestor is not a directory.
  Future<List<String>> _missingChain(String path) async {
    if (path == WorkspacePath.root) return const [];
    final missing = <String>[];
    var current = WorkspacePath.normalize(path);
    while (current != WorkspacePath.root &&
        !await _fileSystem.exists(current)) {
      missing.add(current);
      current = p.posix.dirname(current);
    }
    if (current != WorkspacePath.root) {
      final entry = await _fileSystem.stat(current);
      if (!entry.isDirectory) {
        throw const FilesystemActionException(
          'A parent path is not a directory',
        );
      }
    }
    return missing.reversed.toList(growable: false);
  }

  Future<void> _discardEntries(Iterable<_PriorEntry> entries) async {
    try {
      for (final entry in entries) {
        final snapshotId = entry.snapshotId;
        if (snapshotId == null) continue;
        final snapshot = await _snapshots.dao.findById(snapshotId);
        if (snapshot == null) continue;
        try {
          await _snapshots.storage.delete(snapshot.snapshotPath);
        } catch (_) {
          // Best effort: the row below is still removed so it cannot be reused.
        }
        try {
          await _snapshots.dao.deleteById(snapshotId);
        } catch (_) {
          // Best effort cleanup; the original error is more important.
        }
      }
    } catch (_) {
      // Cleanup must never mask the original failure.
    }
  }
}
