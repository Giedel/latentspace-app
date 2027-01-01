import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../../../../filesystem/sandbox_file_system.dart';
import '../../../../filesystem/workspace_path.dart';
import '../agent_tool.dart';
import '../filesystem_tool_support.dart';
import '../tool_arguments.dart';
import '../tool_reversibility.dart';

class SearchFilesTool implements AgentTool {
  static const maxPreviewLength = 200;
  static const maxContentMatchesPerFile = 5;

  @override
  String get name => 'search_files';

  @override
  String get description =>
      'Search workspace file names and/or text contents. Returns matching '
      'paths with line numbers and short previews.';

  @override
  String get risk => ToolRisk.safe;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.filesystem,
    ToolOperation.find,
    RepeatEffect.reads,
  );

  @override
  ToolReversibility get reversibility => ToolReversibility.noSideEffects;

  @override
  Map<String, Object?> get parameterSchema => {
    'type': 'object',
    'properties': {
      'query': {'type': 'string', 'minLength': 1},
      'path': {'type': 'string', 'minLength': 1},
      'mode': {
        'type': 'string',
        'enum': ['name', 'content', 'both'],
      },
      'case_sensitive': {'type': 'boolean'},
      'max_results': {'type': 'integer', 'minimum': 1, 'maximum': 200},
      'max_file_bytes': {
        'type': 'integer',
        'minimum': 1,
        'maximum': 2 * 1024 * 1024,
      },
    },
    'required': ['query'],
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => filesystemToolAvailability;

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) {
    final rawQuery = ToolArguments.requireString(arguments, 'query');
    final rawPath =
        ToolArguments.optionalString(arguments, 'path') ?? WorkspacePath.root;
    final mode = ToolArguments.optionalString(arguments, 'mode') ?? 'both';
    final caseSensitive = ToolArguments.optionalBool(
      arguments,
      'case_sensitive',
    );
    final maxResults =
        ToolArguments.optionalInt(arguments, 'max_results') ?? 50;
    final maxFileBytes =
        ToolArguments.optionalInt(arguments, 'max_file_bytes') ?? 200 * 1024;

    return runSandbox(() async {
      final fileSystem = context.requireFileSystem();
      final normalizedPath = WorkspacePath.normalize(rawPath);
      final rootEntry = await fileSystem.stat(normalizedPath);
      final entries = rootEntry.isFile
          ? [rootEntry]
          : await fileSystem.list(normalizedPath, recursive: true);

      final query = caseSensitive ? rawQuery : rawQuery.toLowerCase();
      final results = <Map<String, Object?>>[];
      var truncated = false;

      for (final entry in entries) {
        if (!entry.isFile) {
          continue;
        }
        context.throwIfCancelled();
        final nameMatch = _contains(entry.name, query, caseSensitive);
        final contentMatches = _wantsContent(mode)
            ? await _contentMatches(
                fileSystem,
                entry.relativePath,
                entry.sizeBytes,
                query,
                caseSensitive,
                maxFileBytes,
              )
            : const <Map<String, Object?>>[];

        final matches = mode == 'name'
            ? nameMatch
            : mode == 'content'
            ? contentMatches.isNotEmpty
            : nameMatch || contentMatches.isNotEmpty;
        if (!matches) {
          continue;
        }
        if (results.length >= maxResults) {
          truncated = true;
          break;
        }
        results.add({
          'path': entry.relativePath,
          'name_match': nameMatch,
          'content_matches': contentMatches,
        });
      }

      return ToolResult({
        'query': rawQuery,
        'path': normalizedPath,
        'matches': results,
        'truncated': truncated,
      });
    });
  }

  bool _wantsContent(String mode) => mode == 'content' || mode == 'both';

  Future<List<Map<String, Object?>>> _contentMatches(
    SandboxFileSystem fileSystem,
    String path,
    int sizeBytes,
    String query,
    bool caseSensitive,
    int maxFileBytes,
  ) async {
    if (sizeBytes > maxFileBytes) {
      return const [];
    }
    final String contents;
    try {
      contents = await fileSystem.readText(path, maxBytes: maxFileBytes);
    } on SandboxFileSystemException {
      return const [];
    }

    final lines = contents.split('\n');
    final matches = <Map<String, Object?>>[];
    for (var i = 0; i < lines.length; i++) {
      if (!_contains(lines[i], query, caseSensitive)) {
        continue;
      }
      var preview = lines[i].trim();
      if (preview.length > maxPreviewLength) {
        preview = '${preview.substring(0, maxPreviewLength)}...';
      }
      matches.add({'line': i + 1, 'preview': preview});
      if (matches.length >= maxContentMatchesPerFile) {
        break;
      }
    }
    return matches;
  }

  bool _contains(String value, String query, bool caseSensitive) {
    final candidate = caseSensitive ? value : value.toLowerCase();
    return candidate.contains(query);
  }
}
