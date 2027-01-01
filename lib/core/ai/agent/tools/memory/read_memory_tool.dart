import '../../../../memory/memory_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';
import 'memory_tool_support.dart';

/// Reads one active, normal-sensitivity memory by id.
class ReadMemoryTool implements AgentTool {
  ReadMemoryTool(this._memory);

  final MemoryService _memory;

  @override
  String get name => 'read_memory';

  @override
  String get description =>
      'Read one active, normal-sensitivity memory by id. '
      'Sensitive, restricted, or deleted memories are not accessible.';

  @override
  String get risk => ToolRisk.safe;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.memory,
    ToolOperation.read,
    RepeatEffect.reads,
  );

  @override
  ToolReversibility get reversibility => ToolReversibility.noSideEffects;

  @override
  Map<String, Object?> get parameterSchema => {
    'type': 'object',
    'properties': {
      'id': {
        'type': 'string',
        'minLength': 1,
        'maxLength': MemoryToolSupport.maxIdLength,
      },
    },
    'required': ['id'],
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) {
    final id = MemoryToolSupport.requireId(arguments);

    return MemoryToolSupport.guard(() async {
      final hit = await _memory.getById(id);
      if (hit == null ||
          !MemoryToolSupport.isAgentAccessible(
            hit.item,
            workspaceId: context.workspaceId,
          )) {
        throw const ToolExecutionException(
          MemoryToolSupport.notAccessibleMessage,
        );
      }
      return ToolResult(MemoryToolSupport.detail(hit));
    });
  }
}
