import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../database/database_providers.dart';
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

/// The ready-to-use development workspace: persisted row, sandbox filesystem,
/// and snapshot service. Provisioning is idempotent.
final agentWorkspaceProvider = FutureProvider<AgentWorkspace>((ref) async {
  final baseDirectory = await ref.watch(
    agentWorkspaceBaseDirectoryProvider.future,
  );
  return AgentWorkspaceBootstrap(
    workspaceRepository: ref.watch(workspaceRepositoryProvider),
    snapshotDao: ref.watch(fileSnapshotDaoProvider),
    journalDao: ref.watch(domainActionJournalDaoProvider),
    taskDao: ref.watch(agentTaskDaoProvider),
    baseDirectory: baseDirectory,
  ).ensureWorkspace();
});
