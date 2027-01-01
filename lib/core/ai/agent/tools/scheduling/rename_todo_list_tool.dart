import '../../../../database/app_database.dart' show TodoList;
import '../../../../scheduling/scheduling_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../change_check.dart';
import '../tool_arguments.dart';
import '../tool_reversibility.dart';
import 'scheduling_tool_support.dart';

/// Renames an active to-do list.
class RenameTodoListTool implements AgentTool, ChecksChange, FindsTarget {
  RenameTodoListTool(this._scheduling);

  final SchedulingService _scheduling;

  @override
  String get name => 'rename_todo_list';

  @override
  String get description => 'Rename a to-do list by id.';

  @override
  String get risk => ToolRisk.change;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.todos,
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
        'maxLength': SchedulingToolSupport.maxIdLength,
      },
      'name': {
        'type': 'string',
        'minLength': 1,
        'maxLength': SchedulingService.maxListNameLength,
      },
    },
    'required': ['id', 'name'],
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<TargetMatches> findTargets(String words) async =>
      SchedulingToolSupport.listTargets(await _scheduling.findLists(words));

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final id = SchedulingToolSupport.requireId(arguments);
    final name = ToolArguments.requireString(arguments, 'name');

    context.throwIfCancelled();
    final list = await SchedulingToolSupport.guard(
      () => _scheduling.renameList(id, name),
    );
    return ToolResult({'id': list.id, 'name': list.name, 'updated': true});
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
  }) => ChangeState.of(
    isAsRequested:
        after is TodoList &&
        hasText(ToolArguments.requireString(arguments, 'name'), after.name),
  );
}
