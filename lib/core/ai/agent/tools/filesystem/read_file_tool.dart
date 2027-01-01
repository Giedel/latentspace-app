import 'dart:convert';

import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../../../../filesystem/workspace_path.dart';
import '../agent_tool.dart';
import '../filesystem_tool_support.dart';
import '../tool_arguments.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';

class ReadFileTool implements AgentTool {
  static const defaultMaxBytes = 100 * 1024;
  static const absoluteMaxBytes = 5 * 1024 * 1024;

  @override
  String get name => 'read_file';

  @override
  String get description => 'Read a UTF-8 text file inside the workspace.';

  @override
  String get risk => ToolRisk.safe;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.filesystem,
    ToolOperation.read,
    RepeatEffect.reads,
  );

  @override
  ToolReversibility get reversibility => ToolReversibility.noSideEffects;

  @override
  Map<String, Object?> get parameterSchema => {
    'type': 'object',
    'properties': {
      'path': {'type': 'string', 'minLength': 1},
      'max_bytes': {
        'type': 'integer',
        'minimum': 1,
        'maximum': absoluteMaxBytes,
      },
    },
    'required': ['path'],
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
    final maxBytes =
        ToolArguments.optionalInt(arguments, 'max_bytes') ?? defaultMaxBytes;

    return runSandbox(() async {
      final fileSystem = context.requireFileSystem();
      final normalized = WorkspacePath.normalize(path);
      final bytes = await fileSystem.readBytes(normalized, maxBytes: maxBytes);
      final String content;
      try {
        content = utf8.decode(bytes);
      } on FormatException {
        throw ToolExecutionException('File is not valid UTF-8: $normalized');
      }
      return ToolResult({
        'path': normalized,
        'content': content,
        'size_bytes': bytes.length,
        'encoding': 'utf-8',
      });
    });
  }
}
