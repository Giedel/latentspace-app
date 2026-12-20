import '../database/app_database.dart'
    show DomainActionJournalEntry, FileSnapshot;
import '../reversal/reversal_handler.dart';
import 'file_snapshot_service.dart';
import 'filesystem_action_state.dart';
import 'fnv1a_checksum.dart';
import 'sandbox_file_system.dart';
import 'snapshot_storage.dart';
import 'workspace_path.dart';

enum _ReadStatus { ok, unverifiable, error }

class _ReadResult {
  const _ReadResult.ok(this.state) : status = _ReadStatus.ok;
  const _ReadResult.unverifiable()
    : status = _ReadStatus.unverifiable,
      state = null;
  const _ReadResult.error() : status = _ReadStatus.error, state = null;

  final _ReadStatus status;
  final FilesystemEntryState? state;
}

enum _RestoreOutcome { restored, unavailable, damaged, operationFailed }

enum _RemovalOutcome { removed, notEmpty, failed }

/// Reverses filesystem actions recorded by `FilesystemActionJournal`.
///
/// Every path is verified against its recorded prior and expected state before
/// anything is touched. Restorations run before removals, directory parents
/// before children, and a created path is removed only while it still matches
/// the recorded expected state.
class FilesystemReversalHandler implements ReversalHandler {
  FilesystemReversalHandler({
    required SandboxFileSystem fileSystem,
    required FileSnapshotService snapshots,
    required this.workspaceId,
    this.maxVerificationBytes = 5 * 1024 * 1024,
  }) : _fileSystem = fileSystem, // ignore: prefer_initializing_formals
       _snapshots = snapshots; // ignore: prefer_initializing_formals

  final SandboxFileSystem _fileSystem;
  final FileSnapshotService _snapshots;

  /// Workspace this handler may touch; entries from any other are rejected.
  final String workspaceId;

  /// Largest file this handler will read to verify content, matching the
  /// snapshot limit. Larger files are kept and reported, never guessed about.
  final int maxVerificationBytes;

  @override
  String get domain => FilesystemActionManifest.domainName;

  @override
  bool supports(DomainActionJournalEntry entry) =>
      FilesystemActionManifest.supportedActions.contains(entry.action);

  @override
  Future<ReversalResult> reverse(DomainActionJournalEntry entry) async {
    final manifest = FilesystemActionManifest.tryParse(
      domain: entry.domain,
      action: entry.action,
      targetId: entry.targetId,
      priorStateJson: entry.priorStateJson,
      expectedStateJson: entry.expectedStateJson,
      workspaceId: workspaceId,
    );
    if (manifest == null) {
      return _failed(
        'invalid_state',
        'The recorded filesystem state was invalid.',
      );
    }

    final snapshotsByPath = <String, FileSnapshot>{};
    try {
      for (final path in manifest.prior.paths) {
        if (!path.state.exists) continue;
        final snapshot = await _snapshots.dao.findById(path.snapshotId!);
        if (snapshot == null ||
            snapshot.taskId != entry.taskId ||
            snapshot.originalPath != path.path ||
            snapshot.workspaceId != workspaceId ||
            !_kindMatches(snapshot.kind, path.state.kind) ||
            (path.state.kind != FilesystemEntryKind.directory &&
                snapshot.checksum != path.state.checksum)) {
          return _failed(
            'invalid_state',
            'The saved file backup did not match the recorded action.',
          );
        }
        snapshotsByPath[path.path] = snapshot;
      }
    } catch (_) {
      return _failed(
        'invalid_state',
        'The saved file backup could not be read.',
      );
    }

    final priorByPath = {
      for (final path in manifest.prior.paths) path.path: path.state,
    };
    final expectedByPath = {
      for (final path in manifest.expected.paths) path.path: path.state,
    };
    final orderedPaths = priorByPath.keys.toList()..sort(_compareDepth);

    final deleted = <String>[];
    final modified = <String>[];
    final created = <String>[];
    final unchanged = <String>[];
    for (final path in orderedPaths) {
      final prior = priorByPath[path]!;
      final expected = expectedByPath[path]!;
      if (prior == expected) {
        unchanged.add(path);
      } else if (prior.exists && !expected.exists) {
        deleted.add(path);
      } else if (!prior.exists && expected.exists) {
        created.add(path);
      } else {
        modified.add(path);
      }
    }

    var failure = false;
    var conflict = false;
    var restoreBlocked = false;
    var changed = false;
    String? failureReason;

    void recordFailure(String reason) {
      failure = true;
      failureReason ??= reason;
    }

    for (final path in unchanged) {
      final current = await _readSafe(path);
      if (current.status == _ReadStatus.error) {
        recordFailure('reversal_error');
      } else if (current.status == _ReadStatus.unverifiable ||
          current.state != priorByPath[path]) {
        conflict = true;
      }
    }

    // Phase A: restore deleted paths, parents before children, additively.
    for (final path in deleted) {
      final prior = priorByPath[path]!;
      final current = await _readSafe(path);
      if (current.status == _ReadStatus.error) {
        recordFailure('reversal_error');
        restoreBlocked = true;
        continue;
      }
      if (current.status == _ReadStatus.unverifiable) {
        conflict = true;
        restoreBlocked = true;
        continue;
      }
      if (current.state == prior) continue;
      if (current.state!.exists) {
        // The user put something else there; never overwrite it.
        conflict = true;
        restoreBlocked = true;
        continue;
      }
      final outcome = await _restorePrior(
        path,
        prior,
        snapshotsByPath[path]!,
      );
      switch (outcome) {
        case _RestoreOutcome.restored:
          changed = true;
          break;
        case _RestoreOutcome.unavailable:
          recordFailure('snapshot_unavailable');
          restoreBlocked = true;
        case _RestoreOutcome.damaged:
          recordFailure('snapshot_checksum_mismatch');
          restoreBlocked = true;
        case _RestoreOutcome.operationFailed:
          recordFailure('reversal_error');
          restoreBlocked = true;
      }
    }

    // Phase B: restore overwritten content only when the path still holds
    // exactly what the action produced.
    if (!restoreBlocked) {
      for (final path in modified) {
        final prior = priorByPath[path]!;
        final expected = expectedByPath[path]!;
        final current = await _readSafe(path);
        if (current.status == _ReadStatus.error) {
          recordFailure('reversal_error');
          break;
        }
        if (current.status == _ReadStatus.unverifiable) {
          conflict = true;
          continue;
        }
        if (current.state == prior) continue;
        if (current.state != expected) {
          conflict = true;
          continue;
        }
        final outcome = await _restorePrior(
          path,
          prior,
          snapshotsByPath[path]!,
        );
        if (outcome != _RestoreOutcome.restored) {
          recordFailure(switch (outcome) {
            _RestoreOutcome.unavailable => 'snapshot_unavailable',
            _RestoreOutcome.damaged => 'snapshot_checksum_mismatch',
            _ => 'reversal_error',
          });
          break;
        }
        changed = true;
      }
    }

    // Phase C: remove created paths last, children before parents.
    if (!restoreBlocked && !failure) {
      final removals = created.toList()
        ..sort((a, b) => _compareDepth(b, a));
      for (final path in removals) {
        final expected = expectedByPath[path]!;
        final current = await _readSafe(path);
        if (current.status == _ReadStatus.error) {
          recordFailure('reversal_error');
          continue;
        }
        if (current.status == _ReadStatus.unverifiable) {
          conflict = true;
          continue;
        }
        if (!current.state!.exists) continue;
        if (current.state != expected) {
          conflict = true;
          continue;
        }
        switch (await _removeCreated(path, expected)) {
          case _RemovalOutcome.removed:
            changed = true;
            break;
          case _RemovalOutcome.notEmpty:
            conflict = true;
          case _RemovalOutcome.failed:
            recordFailure('reversal_error');
        }
      }
    }

    if (failure) {
      return _failed(
        failureReason ?? 'partial_failure',
        failureReason == 'snapshot_unavailable'
            ? 'A saved file backup is missing, so nothing was changed there.'
            : failureReason == 'snapshot_checksum_mismatch'
            ? 'A saved file backup was damaged, so nothing was changed there.'
            : 'Some file changes could not be undone.',
      );
    }
    if (conflict) {
      if (changed) {
        // Some paths were already reversed, so the journal entry must be
        // preserved: deleting it would discard the remaining recovery data.
        return _failed(
          'partial_failure',
          'Some file changes could not be undone.',
        );
      }
      return const ReversalResult.skipped(
        reasonCode: 'state_changed',
        safeMessage: 'A file changed after the task, so it was kept.',
      );
    }
    // Even a no-op pass lands here: the action's effect is verified absent.
    return const ReversalResult.reversed();
  }

  Future<_ReadResult> _readSafe(String path) async {
    try {
      if (await _fileSystem.exists(path)) {
        final entry = await _fileSystem.stat(path);
        if (entry.isFile && entry.sizeBytes > maxVerificationBytes) {
          return const _ReadResult.unverifiable();
        }
      }
      return _ReadResult.ok(
        await FilesystemStateProbe(
          _fileSystem,
          maxBytes: maxVerificationBytes,
        ).read(path),
      );
    } on SandboxFileSystemException {
      return const _ReadResult.error();
    } on UnsafeWorkspacePathException {
      return const _ReadResult.error();
    }
  }

  Future<_RestoreOutcome> _restorePrior(
    String path,
    FilesystemEntryState prior,
    FileSnapshot snapshot,
  ) async {
    if (prior.kind != FilesystemEntryKind.directory) {
      try {
        final bytes = await _snapshots.storage.load(snapshot.snapshotPath);
        if (Fnv1aChecksum.ofBytes(bytes) != prior.checksum) {
          return _RestoreOutcome.damaged;
        }
      } on SnapshotStorageException {
        return _RestoreOutcome.unavailable;
      } catch (_) {
        return _RestoreOutcome.unavailable;
      }
    }
    try {
      await _snapshots.restoreSnapshotForReversal(snapshot);
    } catch (_) {
      return _RestoreOutcome.operationFailed;
    }
    final after = await _readSafe(path);
    if (after.status != _ReadStatus.ok || after.state != prior) {
      return _RestoreOutcome.operationFailed;
    }
    return _RestoreOutcome.restored;
  }

  Future<_RemovalOutcome> _removeCreated(
    String path,
    FilesystemEntryState expected,
  ) async {
    try {
      if (expected.kind == FilesystemEntryKind.directory) {
        final entries = await _fileSystem.list(path);
        if (entries.isNotEmpty) return _RemovalOutcome.notEmpty;
        await _fileSystem.delete(path, recursive: false);
      } else {
        await _fileSystem.delete(path);
      }
    } catch (_) {
      return _RemovalOutcome.failed;
    }
    final after = await _readSafe(path);
    return after.status == _ReadStatus.ok && !after.state!.exists
        ? _RemovalOutcome.removed
        : _RemovalOutcome.failed;
  }

  bool _kindMatches(String snapshotKind, FilesystemEntryKind kind) {
    return switch (kind) {
      FilesystemEntryKind.file => snapshotKind == 'file',
      FilesystemEntryKind.directory => snapshotKind == 'directory',
      FilesystemEntryKind.symlink => snapshotKind == 'symlink',
      FilesystemEntryKind.missing => false,
    };
  }

  int _depth(String path) => path.split('/').length;

  int _compareDepth(String a, String b) {
    final byDepth = _depth(a).compareTo(_depth(b));
    return byDepth != 0 ? byDepth : a.compareTo(b);
  }

  ReversalResult _failed(String reasonCode, String safeMessage) =>
      ReversalResult.failed(reasonCode: reasonCode, safeMessage: safeMessage);
}
