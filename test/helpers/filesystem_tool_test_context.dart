import 'dart:io';

import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/filesystem_tools.dart';
import 'package:latentspace/core/ai/agent/tools/tool_executor.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/workspace_repository.dart';
import 'package:latentspace/core/filesystem/file_snapshot_service.dart';
import 'package:latentspace/core/filesystem/filesystem_action_journal.dart';
import 'package:latentspace/core/filesystem/snapshot_storage.dart';
import 'package:latentspace/core/filesystem/temp_directory_file_system.dart';

import 'test_database.dart';

/// Shared real-filesystem test environment for the filesystem tools.
class FilesystemToolTestContext {
  FilesystemToolTestContext._({
    required this.database,
    required this.root,
    required this.snapshotDirectory,
    required this.fileSystem,
    required this.snapshots,
    required this.filesystemActions,
    required this.executor,
    required this.toolContext,
    required this.taskId,
    required this.workspaceId,
  });

  final AppDatabase database;
  final Directory root;
  final Directory snapshotDirectory;
  final TempDirectoryFileSystem fileSystem;
  final FileSnapshotService snapshots;
  final FilesystemActionJournal filesystemActions;
  final ToolExecutor executor;
  final ToolContext toolContext;
  final String taskId;
  final String workspaceId;

  Future<ToolResult> run(String toolName, Map<String, Object?> arguments) {
    return executor.execute(
      toolName: toolName,
      arguments: arguments,
      context: toolContext,
    );
  }

  Future<ToolResult> runApproved(
    String toolName,
    Map<String, Object?> arguments,
  ) {
    return executor.execute(
      toolName: toolName,
      arguments: arguments,
      context: toolContext,
      approvalState: ApprovalState.approved,
    );
  }

  Future<void> dispose() async {
    await database.close();
    for (final directory in [root, snapshotDirectory]) {
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    }
  }

  static Future<FilesystemToolTestContext> create() async {
    final database = createTestDatabase();
    final root = await Directory.systemTemp.createTemp(
      'latentspace_tools_root_',
    );
    final snapshotDirectory = await Directory.systemTemp.createTemp(
      'latentspace_tools_snap_',
    );
    final fileSystem = await TempDirectoryFileSystem.open(root);
    final storage = await DirectorySnapshotStorage.open(snapshotDirectory);
    final workspace = await WorkspaceRepository(database.workspaceDao)
        .add(name: 'Workspace', rootUri: 'content://tree/workspace');
    final task = await AgentTaskRepository(database.agentTaskDao)
        .create(userRequest: 'Tool test', workspaceId: workspace.id);
    final snapshots = FileSnapshotService(
      fileSystem: fileSystem,
      storage: storage,
      dao: database.fileSnapshotDao,
    );
    final filesystemActions = FilesystemActionJournal(
      fileSystem: fileSystem,
      snapshots: snapshots,
      journal: database.domainActionJournalDao,
      workspaceId: workspace.id,
    );
    return FilesystemToolTestContext._(
      database: database,
      root: root,
      snapshotDirectory: snapshotDirectory,
      fileSystem: fileSystem,
      snapshots: snapshots,
      filesystemActions: filesystemActions,
      executor: ToolExecutor(registry: createFilesystemToolRegistry()),
      toolContext: ToolContext(
        fileSystem: fileSystem,
        snapshots: snapshots,
        filesystemActions: filesystemActions,
        taskId: task.id,
        workspaceId: workspace.id,
      ),
      taskId: task.id,
      workspaceId: workspace.id,
    );
  }
}
