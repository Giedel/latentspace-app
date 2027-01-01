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

class EditFileTool implements AgentTool, ChecksChange {
  static const maxFileBytes = 5 * 1024 * 1024;

  @override
  String get name => 'edit_file';

  @override
  String get description =>
      'Replace literal text in an existing UTF-8 file. The original file is '
      'snapshotted before writing so the edit can be rolled back.';

  @override
  String get risk => ToolRisk.destructive;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.filesystem,
    ToolOperation.change,
    RepeatEffect.sets,
  );

  @override
  ToolReversibility get reversibility =>
      ToolReversibility.conditionallyReversible;

  @override
  Map<String, Object?> get parameterSchema => {
    'type': 'object',
    'properties': {
      'path': {'type': 'string', 'minLength': 1},
      'old_text': {'type': 'string', 'minLength': 1},
      'new_text': {'type': 'string'},
      'replace_all': {'type': 'boolean'},
      'expected_replacements': {'type': 'integer', 'minimum': 1},
    },
    'required': ['path', 'old_text', 'new_text'],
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
    final oldText = ToolArguments.requireString(arguments, 'old_text');
    final newText = ToolArguments.requireString(arguments, 'new_text');
    final replaceAll = ToolArguments.optionalBool(arguments, 'replace_all');
    final expected = ToolArguments.optionalInt(
      arguments,
      'expected_replacements',
    );

    return runSandbox(() async {
      final fileSystem = context.requireFileSystem();
      final actions = context.requireFilesystemActions();
      final normalized = WorkspacePath.normalize(path);
      await rejectSymlink(
        fileSystem,
        normalized,
        message:
            'Cannot edit "$normalized" because the path is a symbolic '
            'link',
      );
      final original = await fileSystem.readText(
        normalized,
        maxBytes: maxFileBytes,
      );
      final matches = _countOccurrences(original, oldText);
      if (matches == 0) {
        throw ToolExecutionException(
          'Text to replace was not found in: $normalized',
        );
      }
      if (matches > 1 && !replaceAll) {
        throw ToolExecutionException(
          'Text occurs $matches times in $normalized; set replace_all to true '
          'or provide a more specific old_text',
        );
      }
      if (expected != null && matches != expected) {
        throw ToolExecutionException(
          'Expected $expected replacement(s) but found $matches in $normalized',
        );
      }

      final updated = replaceAll
          ? original.replaceAll(oldText, newText)
          : original.replaceFirst(oldText, newText);
      final record = await actions.recordEdit(
        taskId: context.requireTaskId(),
        toolCallId: context.toolCallId,
        path: normalized,
        updatedContent: updated,
      );

      context.throwIfCancelled();
      await journalMutation(
        actions: actions,
        record: record,
        failureDetails: 'The file edit did not complete',
        mutation: () => fileSystem.writeText(normalized, updated),
      );
      await verifyJournaledChange(
        actions: actions,
        record: record,
        path: normalized,
      );

      return ToolResult({
        'path': normalized,
        'replacements': matches,
        'size_bytes_before': utf8.encode(original).length,
        'size_bytes_after': utf8.encode(updated).length,
      });
    });
  }

  int _countOccurrences(String source, String pattern) {
    var count = 0;
    var index = 0;
    while (index < source.length) {
      final found = source.indexOf(pattern, index);
      if (found == -1) {
        break;
      }
      count++;
      index = found + pattern.length;
    }
    return count;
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
