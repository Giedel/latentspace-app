import 'dart:io';

import 'package:path/path.dart' as p;

import '../database/app_database.dart';
import '../database/daos/file_snapshot_dao.dart';
import '../database/repositories/workspace_repository.dart';
import '../filesystem/file_snapshot_service.dart';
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
    required this.baseDirectory,
  });

  static const String label = 'Development Workspace';
  static const String _workspaceDirName = 'workspace';
  static const String _snapshotDirName = 'snapshots';

  final WorkspaceRepository workspaceRepository;
  final FileSnapshotDao snapshotDao;
  final Directory baseDirectory;

  Future<AgentWorkspace> ensureWorkspace() async {
    final workspaceDir = Directory(
      p.join(baseDirectory.path, _workspaceDirName),
    );
    final snapshotDir = Directory(p.join(baseDirectory.path, _snapshotDirName));
    await workspaceDir.create(recursive: true);
    await snapshotDir.create(recursive: true);

    final fileSystem = await TempDirectoryFileSystem.open(workspaceDir);
    final rootPath = await workspaceDir.resolveSymbolicLinks();

    final workspace = await _ensureWorkspaceRow(rootPath);
    final storage = await DirectorySnapshotStorage.open(snapshotDir);
    final snapshots = FileSnapshotService(
      fileSystem: fileSystem,
      storage: storage,
      dao: snapshotDao,
    );

    return AgentWorkspace(
      workspaceId: workspace.id,
      label: label,
      rootPath: rootPath,
      fileSystem: fileSystem,
      snapshots: snapshots,
    );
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
