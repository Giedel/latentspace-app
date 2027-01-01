import 'dart:io';

import '../../../filesystem/file_snapshot_service.dart';
import '../../../filesystem/filesystem_action_journal.dart';
import '../../../filesystem/filesystem_action_state.dart';
import '../../../filesystem/sandbox_file_system.dart';
import '../../../filesystem/workspace_path.dart';
import 'agent_tool.dart';
import 'change_check.dart';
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
  } on FilesystemActionException catch (error) {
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

/// Runs a journaled filesystem mutation.
///
/// A cancellation keeps the entry reversible as a no-op. Any other failure
/// marks the entry unresolved first, so later closeout can never discard a
/// possibly partial mutation.
Future<T> journalMutation<T>({
  required FilesystemActionJournal actions,
  required FilesystemActionRecord record,
  required String failureDetails,
  required Future<T> Function() mutation,
}) async {
  try {
    return await mutation();
  } on ToolCancelledException {
    rethrow;
  } catch (_) {
    try {
      await actions.markUnresolved(record, details: failureDetails);
    } catch (_) {
      // Never mask the mutation failure.
    }
    rethrow;
  }
}

/// Verifies a journaled mutation and marks it unresolved when it does not match.
Future<void> verifyJournaledChange({
  required FilesystemActionJournal actions,
  required FilesystemActionRecord record,
  required String path,
}) async {
  if (await actions.verify(record)) {
    return;
  }
  try {
    await actions.markUnresolved(
      record,
      details: 'Filesystem change could not be verified',
    );
  } catch (_) {
    // Never mask the verification failure.
  }
  throw ToolExecutionException('The change could not be verified: $path');
}

/// What the running call did to the workspace, for `ChecksChange`.
///
/// Before a call nothing is recorded, which means unchanged.
Future<FilesystemCallState> storedFileChange(ToolContext context) =>
    switch ((context.filesystemActions, context.toolCallId)) {
      (final actions?, final id?) => actions.stateOfCall(
        taskId: context.requireTaskId(),
        toolCallId: id,
      ),
      _ => Future.value(FilesystemCallState.unchanged),
    };

/// A file tool returns only after [verifyJournaledChange] found its change, so
/// a [result] is proof. After an error the recorded paths decide.
ChangeState compareFileChange(Object? after, ToolResult? result) =>
    ChangeState.of(
      isAsRequested: result != null || after == FilesystemCallState.made,
    );
