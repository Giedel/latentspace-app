import 'dart:io';

import '../../../filesystem/file_snapshot_service.dart';
import '../../../filesystem/sandbox_file_system.dart';
import '../../../filesystem/workspace_path.dart';
import 'agent_tool.dart';
import 'tool_exceptions.dart';

/// Availability shared by every filesystem tool.
const filesystemToolAvailability = ToolAvailability(
  requiredCapabilities: {ToolCapability.fileSystem},
);

/// Maps filesystem and snapshot failures to [ToolExecutionException].
Future<T> runSandbox<T>(Future<T> Function() action) async {
  try {
    return await action();
  } on UnsafeWorkspacePathException catch (error) {
    throw ToolExecutionException(
      'Unsafe path "${error.rawPath}": ${error.reason}',
    );
  } on SandboxFileSystemException catch (error) {
    throw ToolExecutionException(error.message);
  } on FileSnapshotException catch (error) {
    throw ToolExecutionException(error.message);
  } on FileSystemException catch (error) {
    throw ToolExecutionException(
      error.message.isEmpty ? error.toString() : error.message,
    );
  }
}

/// Throws [ToolExecutionException] with [message] when [path] exists as a
/// symbolic link.
///
/// Destructive tools call this before capturing snapshots so a refused
/// mutation never leaves a stray snapshot row behind and a write never lands
/// on the link's target.
Future<void> rejectSymlink(
  SandboxFileSystem fileSystem,
  String path, {
  required String message,
}) async {
  if (!await fileSystem.exists(path)) {
    return;
  }
  final entry = await fileSystem.stat(path);
  if (entry.isSymlink) {
    throw ToolExecutionException(message);
  }
}

/// Captures a file, symbolic link, or directory tree before a destructive
/// change.
///
/// Directory entries are recorded as well as their contents so empty
/// directories can be restored. Returns the number of files and symbolic links
/// snapshotted.
Future<int> captureBeforeChange(ToolContext context, String path) async {
  final fileSystem = context.requireFileSystem();
  if (!await fileSystem.exists(path)) {
    return 0;
  }
  final entry = await fileSystem.stat(path);
  final snapshots = context.requireSnapshots();
  final taskId = context.requireTaskId();

  Future<void> capture(String entryPath, {String kind = 'file'}) {
    return snapshots.capture(
      taskId: taskId,
      workspaceId: context.workspaceId,
      toolCallId: context.toolCallId,
      path: entryPath,
      kind: kind,
    );
  }

  if (entry.isSymlink) {
    await capture(entry.relativePath, kind: 'symlink');
    return 1;
  }
  if (entry.isFile) {
    await capture(entry.relativePath);
    return 1;
  }
  if (!entry.isDirectory) {
    return 0;
  }

  await capture(entry.relativePath, kind: 'directory');
  final entries = await fileSystem.list(
    path,
    recursive: true,
    includeSymlinks: true,
  );
  var count = 0;
  for (final child in entries) {
    if (child.isSymlink) {
      await capture(child.relativePath, kind: 'symlink');
      count++;
    } else if (child.isDirectory) {
      await capture(child.relativePath, kind: 'directory');
    } else if (child.isFile) {
      await capture(child.relativePath);
      count++;
    }
  }
  return count;
}
