import '../../../../memory/memory_models.dart';
import '../../../../memory/memory_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../change_check.dart';
import '../tool_arguments.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';
import 'memory_tool_support.dart';

/// Updates an existing normal-sensitivity memory with a new revision.
class CorrectMemoryTool implements AgentTool, ChecksChange {
  CorrectMemoryTool(this._memory);

  final MemoryService _memory;

  @override
  String get name => 'correct_memory';

  @override
  String get description =>
      'Correct an existing active, normal-sensitivity memory by id, creating '
      'a new revision while keeping its audit history.';

  @override
  String get risk => ToolRisk.change;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.memory,
    ToolOperation.change,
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
      'value': {
        'type': 'string',
        'minLength': 1,
        'maxLength': MemoryToolSupport.maxValueLength,
      },
    },
    'required': ['id', 'value'],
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
    final value = ToolArguments.requireString(arguments, 'value');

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
      final result = await _memory.correct(
        id: id,
        value: value,
        actor: MemoryEventActor.agent,
      );
      return ToolResult({
        'id': result.item.id,
        'outcome': result.outcome.name,
        'revision': result.item.revision,
      });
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
  }) => ChangeState.of(
    isAsRequested:
        after is MemoryItem && MemoryToolSupport.hasValueOf(after, arguments),
  );
}
