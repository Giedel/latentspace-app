import '../../../../scheduling/scheduling_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../change_check.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';
import 'scheduling_tool_support.dart';

/// Soft-deletes an active to-do list and keeps its to-dos.
class DeleteTodoListTool
    implements AgentTool, ChecksChange, NamesTarget, FindsTarget {
  DeleteTodoListTool(this._scheduling);

  final SchedulingService _scheduling;

  @override
  String get name => 'delete_todo_list';

  @override
  String get description =>
      'Delete a to-do list by id. Its to-dos are kept, without a list. The '
      'list stays recoverable in the trash.';

  @override
  String get risk => ToolRisk.destructive;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.todos,
    ToolOperation.delete,
    RepeatEffect.sets,
  );

  @override
  ToolReversibility get reversibility =>
      ToolReversibility.conditionallyReversible;

  @override
  Map<String, Object?> get parameterSchema => {
    'type': 'object',
    'properties': {
      'id': {
        'type': 'string',
        'minLength': 1,
        'maxLength': SchedulingToolSupport.maxIdLength,
      },
    },
    'required': ['id'],
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<String?> targetName(Map<String, Object?> arguments) async =>
      (await _scheduling.getList('${arguments['id']}'))?.name;

  @override
  Future<TargetMatches> findTargets(String words) async =>
      SchedulingToolSupport.listTargets(await _scheduling.findLists(words));

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final id = SchedulingToolSupport.requireId(arguments);
    final list = await _scheduling.getList(id);
    if (list == null) {
      throw const ToolExecutionException('List not found or no longer active');
    }

    context.throwIfCancelled();
    await SchedulingToolSupport.guard(() => _scheduling.deleteList(id));
    return ToolResult({
      'id': id,
      'name': list.name,
      'deleted': true,
      'todos_kept': true,
    });
  }

  @override
  Future<Object?> stored(ToolContext context, Map<String, Object?> arguments) =>
      _scheduling.getList(SchedulingToolSupport.requireId(arguments));

  @override
  ChangeState compare(
    Map<String, Object?> arguments, {
    required Object? before,
    required Object? after,
    required ToolResult? result,
  }) => deletedState(before, after);
}
