import '../../../../memory/memory_models.dart';
import '../../../../memory/memory_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../change_check.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';
import 'memory_tool_support.dart';

/// Soft-deletes an active, normal-sensitivity memory.
class DeleteMemoryTool implements AgentTool, ChecksChange, NamesTarget {
  DeleteMemoryTool(this._memory);

  final MemoryService _memory;

  @override
  String get name => 'delete_memory';

  @override
  String get description =>
      'Soft-delete an active, normal-sensitivity memory by id. The memory '
      'remains recoverable; this tool never permanently purges it.';

  @override
  String get risk => ToolRisk.destructive;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.memory,
    ToolOperation.delete,
    RepeatEffect.sets,
  );

  @override
  ToolReversibility get reversibility => ToolReversibility.irreversible;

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
  Future<String?> targetName(Map<String, Object?> arguments) async {
    final memory = await _memory.getById('${arguments['id']}');
    final item = memory?.item;
    return item != null && MemoryToolSupport.isAgentAccessible(item)
        ? item.value
        : null;
  }

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) {
    final id = MemoryToolSupport.requireId(arguments);

    return MemoryToolSupport.guard(() async {
      final existing = await _memory.getById(id);
      if (existing == null ||
          !MemoryToolSupport.isAgentAccessible(
            existing.item,
            workspaceId: context.workspaceId,
          )) {
        throw const ToolExecutionException(
          MemoryToolSupport.notAccessibleMessage,
        );
      }
      context.throwIfCancelled();
      await _memory.softDelete(id, actor: MemoryEventActor.agent);
      return ToolResult({'id': id, 'deleted': true});
    });
  }

  @override
  Future<Object?> stored(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async =>
      (await _memory.getById(MemoryToolSupport.requireId(arguments)))?.item;

  @override
  ChangeState compare(
    Map<String, Object?> arguments, {
    required Object? before,
    required Object? after,
    required ToolResult? result,
  }) => deletedState(before, after);
}
