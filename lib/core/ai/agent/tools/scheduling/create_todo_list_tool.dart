import '../../../../database/app_database.dart' show TodoList;
import '../../../../scheduling/scheduling_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../change_check.dart';
import '../tool_arguments.dart';
import '../tool_reversibility.dart';
import 'scheduling_tool_support.dart';

/// Creates an empty to-do list.
class CreateTodoListTool implements AgentTool, ChecksChange {
  CreateTodoListTool(this._scheduling);

  final SchedulingService _scheduling;

  @override
  String get name => 'create_todo_list';

  @override
  String get description =>
      'Create a to-do list, such as Groceries. create_todo with a list name '
      'also creates the list.';

  @override
  String get risk => ToolRisk.change;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.todos,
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
      'name': {
        'type': 'string',
        'minLength': 1,
        'maxLength': SchedulingService.maxListNameLength,
      },
    },
    'required': ['name'],
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final name = ToolArguments.requireString(arguments, 'name');

    context.throwIfCancelled();
    final list = await SchedulingToolSupport.guard(
      () => _scheduling.createList(name, id: context.toolCallId),
    );
    return ToolResult({'id': list.id, 'name': list.name, 'created': true});
  }

  @override
  Future<Object?> stored(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final id = context.toolCallId;
    return id == null ? null : _scheduling.getList(id);
  }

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
