import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../database/database_providers.dart';
import '../filesystem/snapshot_storage.dart';
import 'agent_workspace.dart';
import 'agent_workspace_bootstrap.dart';

/// Base directory for the app-private development workspace.
///
/// Kept separate so tests can override the workspace provider directly without
/// touching platform plugin channels.
final agentWorkspaceBaseDirectoryProvider = FutureProvider<Directory>((
  ref,
) async {
  final support = await getApplicationSupportDirectory();
  return Directory(p.join(support.path, 'agent_workspace'));
});

/// Approved snapshot storage location, resolved once and pinned.
///
/// It never creates the directory or the workspace row. A null
/// [SnapshotStorageRoot.canonicalPath] means the location could not be
/// confirmed safely and must not be trusted.
final snapshotStorageRootProvider = FutureProvider<SnapshotStorageRoot>((
  ref,
) async {
  final base = await ref.watch(agentWorkspaceBaseDirectoryProvider.future);
  final snapshotDirectory = Directory(p.join(base.path, 'snapshots'));
  try {
    // Resolve the application support directory first, then build the
    // expected parent from that resolved path.
    final resolvedParent = await base.parent.resolveSymbolicLinks();
    final expectedBase = p.normalize(
      p.join(resolvedParent, p.basename(base.path)),
    );
    final baseType = await FileSystemEntity.type(
      base.path,
      followLinks: false,
    );
    if (baseType == FileSystemEntityType.link ||
        (baseType != FileSystemEntityType.notFound &&
            baseType != FileSystemEntityType.directory)) {
      return SnapshotStorageRoot(directory: snapshotDirectory);
    }
    if (baseType == FileSystemEntityType.directory) {
      final resolvedBase = await base.resolveSymbolicLinks();
      if (!p.equals(resolvedBase, expectedBase)) {
        return SnapshotStorageRoot(directory: snapshotDirectory);
      }
    }
    return SnapshotStorageRoot(
      directory: snapshotDirectory,
      canonicalPath: p.normalize(p.join(expectedBase, 'snapshots')),
    );
  } catch (_) {
    return SnapshotStorageRoot(directory: snapshotDirectory);
  }
});

/// The ready-to-use development workspace: persisted row, sandbox filesystem,
/// and snapshot service. Provisioning is idempotent.
final agentWorkspaceProvider = FutureProvider<AgentWorkspace>((ref) async {
  final baseDirectory = await ref.watch(
    agentWorkspaceBaseDirectoryProvider.future,
  );
  final snapshotRoot = await ref.watch(snapshotStorageRootProvider.future);
  final canonicalSnapshotRoot = snapshotRoot.canonicalPath;
  if (canonicalSnapshotRoot == null) {
    throw const SnapshotStorageException(
      'The agent workspace location could not be confirmed safely',
    );
  }
  return AgentWorkspaceBootstrap(
    workspaceRepository: ref.watch(workspaceRepositoryProvider),
    snapshotDao: ref.watch(fileSnapshotDaoProvider),
    journalDao: ref.watch(domainActionJournalDaoProvider),
    taskDao: ref.watch(agentTaskDaoProvider),
    baseDirectory: baseDirectory,
    expectedSnapshotRoot: canonicalSnapshotRoot,
  ).ensureWorkspace();
});
