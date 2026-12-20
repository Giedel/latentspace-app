import '../filesystem/file_snapshot_service.dart';
import '../filesystem/filesystem_action_journal.dart';
import '../filesystem/filesystem_task_closeout.dart';
import '../filesystem/sandbox_file_system.dart';

/// Immutable handle to an agent workspace that is ready for task execution.
///
/// It bundles the persisted workspace identity with the sandbox filesystem and
/// snapshot service required by the filesystem tools. Callers must not create
/// their own filesystem; this is the single source used by the agent UI.
class AgentWorkspace {
  const AgentWorkspace({
    required this.workspaceId,
    required this.label,
    required this.rootPath,
    required this.fileSystem,
    required this.snapshots,
    required this.filesystemActions,
    required this.taskCloseout,
  });

  /// Primary key of the persisted `workspaces` row.
  final String workspaceId;

  /// Human-readable label, e.g. `Development Workspace`.
  final String label;

  /// Absolute on-device path backing the sandbox.
  final String rootPath;

  final SandboxFileSystem fileSystem;
  final FileSnapshotService snapshots;
  final FilesystemActionJournal filesystemActions;
  final FilesystemTaskCloseout taskCloseout;
}
