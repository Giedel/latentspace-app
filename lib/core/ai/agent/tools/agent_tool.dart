import '../../../filesystem/sandbox_file_system.dart';
import '../../../filesystem/file_snapshot_service.dart';
import 'tool_exceptions.dart';

/// Per-call dependencies handed to a tool by the agent engine.
///
/// Tools never construct their own filesystem or snapshot service, which keeps
/// them independent of Android SAF and easy to test.
class ToolContext {
  const ToolContext({
    required this.fileSystem,
    this.snapshots,
    this.taskId,
    this.workspaceId,
    this.toolCallId,
  });

  final SandboxFileSystem fileSystem;
  final FileSnapshotService? snapshots;
  final String? taskId;
  final String? workspaceId;
  final String? toolCallId;

  SandboxFileSystem requireFileSystem() => fileSystem;

  String requireTaskId() {
    final id = taskId;
    if (id == null || id.isEmpty) {
      throw const ToolExecutionException(
        'A task id is required for this operation',
      );
    }
    return id;
  }

  FileSnapshotService requireSnapshots() {
    final service = snapshots;
    if (service == null) {
      throw const ToolExecutionException(
        'Snapshot service is required for this operation',
      );
    }
    return service;
  }
}

/// JSON-serializable output of a successful tool call.
class ToolResult {
  const ToolResult(this.data);

  final Map<String, Object?> data;

  Map<String, Object?> toJson() => data;
}

/// Contract implemented by every agent tool.
abstract interface class AgentTool {
  /// Stable identifier used by the model and registry (`snake_case`).
  String get name;

  String get description;

  /// One of the values in `ToolRisk`.
  String get risk;

  /// JSON-schema-like description of the accepted arguments.
  ///
  /// The supported subset is validated by `ToolArgumentValidator`.
  Map<String, Object?> get parameterSchema;

  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  );
}
