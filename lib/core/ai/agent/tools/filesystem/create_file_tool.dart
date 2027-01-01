import 'dart:convert';

import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../../../../filesystem/workspace_path.dart';
import '../agent_tool.dart';
import '../change_check.dart';
import '../filesystem_tool_support.dart';
import '../tool_arguments.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';

class CreateFileTool implements AgentTool, ChecksChange {
  @override
  String get name => 'create_file';

  @override
  String get description =>
      'Create a UTF-8 text file inside the workspace. Existing files are only '
      'replaced when overwrite is true, and the original is snapshotted first.';

  @override
  String get risk => ToolRisk.destructive;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.filesystem,
    ToolOperation.add,
    RepeatEffect.adds,
  );

  @override
  ToolReversibility get reversibility =>
      ToolReversibility.conditionallyReversible;

  @override
  Map<String, Object?> get parameterSchema => {
    'type': 'object',
    'properties': {
      'path': {'type': 'string', 'minLength': 1},
      'content': {'type': 'string'},
      'overwrite': {'type': 'boolean'},
      'create_parents': {'type': 'boolean'},
    },
    'required': ['path', 'content'],
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => filesystemToolAvailability;

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) {
    final path = ToolArguments.requireString(arguments, 'path');
    final content = ToolArguments.requireString(arguments, 'content');
    final overwrite = ToolArguments.optionalBool(arguments, 'overwrite');
    final createParents = ToolArguments.optionalBool(
      arguments,
      'create_parents',
    );

    return runSandbox(() async {
      final fileSystem = context.requireFileSystem();
      final actions = context.requireFilesystemActions();
      final normalized = WorkspacePath.normalize(path);
      await rejectSymlink(
        fileSystem,
        normalized,
        message:
            'Cannot create a file at "$normalized" because the path is a '
            'symbolic link',
      );
      final existed = await fileSystem.exists(normalized);
      if (existed) {
        final entry = await fileSystem.stat(normalized);
        if (entry.isDirectory) {
          throw ToolExecutionException(
            'Cannot create a file over a directory: $normalized',
          );
        }
        if (!overwrite) {
          throw ToolExecutionException(
            'File already exists: $normalized (set overwrite to true)',
          );
        }
      }

      final record = await actions.recordWrite(
        taskId: context.requireTaskId(),
        toolCallId: context.toolCallId,
        path: normalized,
        content: content,
        createParents: createParents,
      );

      context.throwIfCancelled();
      await journalMutation(
        actions: actions,
        record: record,
        failureDetails: 'The file write did not complete',
        mutation: () => fileSystem.writeText(
          normalized,
          content,
          createParents: createParents,
        ),
      );
      await verifyJournaledChange(
        actions: actions,
        record: record,
        path: normalized,
      );

      return ToolResult({
        'path': normalized,
        'size_bytes': utf8.encode(content).length,
        'created': !existed,
        'overwritten': existed,
      });
    });
  }

  @override
  Future<Object?> stored(ToolContext context, Map<String, Object?> arguments) =>
      storedFileChange(context);

  @override
  ChangeState compare(
    Map<String, Object?> arguments, {
    required Object? before,
    required Object? after,
    required ToolResult? result,
  }) => compareFileChange(after, result);
}
