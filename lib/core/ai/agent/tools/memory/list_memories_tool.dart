import '../../../../memory/memory_models.dart';
import '../../../../memory/memory_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../tool_arguments.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';
import 'memory_tool_support.dart';

/// Lists active, non-sensitive memories for the current workspace.
class ListMemoriesTool implements AgentTool {
  ListMemoriesTool(this._memory);

  final MemoryService _memory;

  @override
  String get name => 'list_memories';

  @override
  String get description =>
      'List active, normal-sensitivity memories saved for the user. '
      'Sensitive and restricted memories are never returned.';

  @override
  String get risk => ToolRisk.safe;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.memory,
    ToolOperation.find,
    RepeatEffect.reads,
  );

  @override
  ToolReversibility get reversibility => ToolReversibility.noSideEffects;

  @override
  Map<String, Object?> get parameterSchema => {
    'type': 'object',
    'properties': {
      'kind': {
        'type': 'string',
        'enum': MemoryKind.values.map((k) => k.wire).toList(growable: false),
      },
      'limit': {
        'type': 'integer',
        'minimum': 1,
        'maximum': MemoryToolSupport.maxListLimit,
      },
    },
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) {
    final kind = MemoryToolSupport.optionalKind(arguments);
    final limit =
        ToolArguments.optionalInt(arguments, 'limit') ??
        MemoryToolSupport.defaultListLimit;
    if (limit < 1 || limit > MemoryToolSupport.maxListLimit) {
      throw const ToolValidationException('limit must be between 1 and 50');
    }

    return MemoryToolSupport.guard(() async {
      final workspaceId = MemoryToolSupport.normalizeWorkspaceId(
        context.workspaceId,
      );
      final filtered = <MemoryHit>[];
      var offset = 0;
      // Page past foreign-workspace rows when querying global scope, because
      // MemoryItemDao omits the workspace filter for null workspaceId.
      final pageSize = workspaceId == null ? MemoryQuery.maxLimit : limit;
      while (filtered.length < limit) {
        final hits = await _memory.query(
          MemoryQuery(
            kind: kind,
            state: MemoryState.active,
            sensitivity: MemorySensitivity.normal,
            workspaceId: workspaceId,
            limit: pageSize,
            offset: offset,
          ),
        );
        for (final hit in hits) {
          if (MemoryToolSupport.isAgentAccessible(
            hit.item,
            workspaceId: workspaceId,
          )) {
            filtered.add(hit);
            if (filtered.length >= limit) break;
          }
        }
        if (workspaceId != null || hits.length < pageSize) break;
        offset += pageSize;
      }
      return ToolResult(MemoryToolSupport.listResult(filtered));
    });
  }
}
