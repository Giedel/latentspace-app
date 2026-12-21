import 'dart:io';

import 'package:path/path.dart' as p;

import '../database/app_database.dart';
import '../database/daos/agent_task_dao.dart';
import '../database/daos/domain_action_journal_dao.dart';
import '../database/daos/file_snapshot_dao.dart';
import '../database/repositories/workspace_repository.dart';
import '../filesystem/file_snapshot_service.dart';
import '../filesystem/filesystem_action_journal.dart';
import '../filesystem/filesystem_task_closeout.dart';
import '../filesystem/snapshot_storage.dart';
import '../filesystem/temp_directory_file_system.dart';
import 'agent_workspace.dart';

/// Provisions the single, app-private **development** workspace used by the
/// Phase C3 approval interface.
///
/// Android SAF is intentionally out of scope, so the workspace is backed by the
/// existing temporary-directory filesystem under the app support directory.
/// Provisioning is idempotent: repeated calls reuse the persisted workspace row
/// and the same on-disk root.
///
/// This is clearly a development workspace, not a user-selected SAF tree.
class AgentWorkspaceBootstrap {
  AgentWorkspaceBootstrap({
    required this.workspaceRepository,
    required this.snapshotDao,
    required this.journalDao,
    required this.taskDao,
    required this.baseDirectory,
    required this.expectedSnapshotRoot,
    this.beforeDirectoryCreation,
    this.afterDirectoryCreation,
    this.beforeServicesOpen,
  });

  static const String label = 'Development Workspace';
  static const String _workspaceDirName = 'workspace';
  static const String _snapshotDirName = 'snapshots';

  final WorkspaceRepository workspaceRepository;
  final FileSnapshotDao snapshotDao;
  final DomainActionJournalDao journalDao;
  final AgentTaskDao taskDao;
  final Directory baseDirectory;

  /// Approved canonical snapshot root. The parent is derived from it.
  final String expectedSnapshotRoot;

  /// Test hooks around directory creation and service opening.
  ///
  /// Production callers leave them null. They exist so parent-replacement
  /// races can be reproduced deterministically in tests.
  final Future<void> Function()? beforeDirectoryCreation;
  final Future<void> Function()? afterDirectoryCreation;
  final Future<void> Function()? beforeServicesOpen;

  Future<AgentWorkspace> ensureWorkspace() async {
    final workspaceDir = Directory(
      p.join(baseDirectory.path, _workspaceDirName),
    );
    final snapshotDir = Directory(p.join(baseDirectory.path, _snapshotDirName));
    final expectedBase = p.dirname(expectedSnapshotRoot);
    final expectedWorkspaceRoot = p.join(expectedBase, _workspaceDirName);

    // Never create directories through a symlinked or redirected parent.
    await _verifyParent(expectedBase, allowMissing: true);

    // Inspect both paths before creating either: a link or non-directory must
    // never be created through.
    for (final directory in [workspaceDir, snapshotDir]) {
      final type = await FileSystemEntity.type(
        directory.path,
        followLinks: false,
      );
      if (type != FileSystemEntityType.notFound &&
          type != FileSystemEntityType.directory) {
        throw const SnapshotStorageException(
          'The agent workspace directories are not safe to create',
        );
      }
    }

    await beforeDirectoryCreation?.call();
    await workspaceDir.create(recursive: true);
    await snapshotDir.create(recursive: true);
    await afterDirectoryCreation?.call();
    await _verifyParent(expectedBase, allowMissing: false);
    final snapshotType = await FileSystemEntity.type(
      snapshotDir.path,
      followLinks: false,
    );
    if (snapshotType != FileSystemEntityType.directory) {
      throw const SnapshotStorageException(
        'Snapshot storage root must be a real directory',
      );
    }
    final resolvedSnapshot = await snapshotDir.resolveSymbolicLinks();
    if (!p.equals(resolvedSnapshot, expectedSnapshotRoot)) {
      throw const SnapshotStorageException(
        'Snapshot storage root does not match the approved location',
      );
    }

    await beforeServicesOpen?.call();
    // Both services must validate before any workspace row is written.
    final fileSystem = await TempDirectoryFileSystem.open(
      workspaceDir,
      expectedCanonicalRoot: expectedWorkspaceRoot,
    );
    final storage = await DirectorySnapshotStorage.open(
      snapshotDir,
      expectedCanonicalRoot: expectedSnapshotRoot,
    );
    final rootPath = fileSystem.canonicalRoot;

    final workspace = await _ensureWorkspaceRow(rootPath);    final snapshots = FileSnapshotService(
      fileSystem: fileSystem,
      storage: storage,
      dao: snapshotDao,
    );
    final filesystemActions = FilesystemActionJournal(
      fileSystem: fileSystem,
      snapshots: snapshots,
      journal: journalDao,
      workspaceId: workspace.id,
    );
    final taskCloseout = FilesystemTaskCloseout(
      journal: journalDao,
      snapshots: snapshotDao,
      storage: storage,
      tasks: taskDao,
    );

    return AgentWorkspace(
      workspaceId: workspace.id,
      label: label,
      rootPath: rootPath,
      fileSystem: fileSystem,
      snapshots: snapshots,
      filesystemActions: filesystemActions,
      taskCloseout: taskCloseout,
    );
  }

  /// Requires the workspace parent to be a real directory at [expectedBase].
  ///
  /// [allowMissing] is true only before first-time creation. A symlink is
  /// rejected even when the target exists.
  Future<void> _verifyParent(
    String expectedBase, {
    required bool allowMissing,
  }) async {
    final type = await FileSystemEntity.type(
      baseDirectory.path,
      followLinks: false,
    );
    if (type == FileSystemEntityType.notFound && allowMissing) return;
    if (type != FileSystemEntityType.directory) {
      throw const SnapshotStorageException(
        'The agent workspace directory is not a real directory',
      );
    }
    final resolved = await baseDirectory.resolveSymbolicLinks();
    if (!p.equals(resolved, expectedBase)) {
      throw const SnapshotStorageException(
        'The agent workspace directory is not at the approved location',
      );
    }
  }

  Future<Workspace> _ensureWorkspaceRow(String rootPath) async {
    final existing = await workspaceRepository.findByRootUri(rootPath);
    if (existing != null) {
      return existing;
    }
    try {
      return await workspaceRepository.add(name: label, rootUri: rootPath);
    } on WorkspaceAlreadyExistsException {
      // Another caller provisioned the same root concurrently.
      final raced = await workspaceRepository.findByRootUri(rootPath);
      if (raced != null) {
        return raced;
      }
      rethrow;
    }
  }
}
