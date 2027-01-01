import '../../../../scheduling/scheduling_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../tool_arguments.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';
import 'scheduling_tool_support.dart';

/// Lists to-dos, of one list or of all, and the names of the lists.
class ListTodosTool implements AgentTool {
  ListTodosTool(this._scheduling);

  final SchedulingService _scheduling;

  @override
  String get name => 'list_todos';

  @override
  String get description =>
      'Show the to-dos and the to-do lists. Give list to see one list only. '
      'Done to-dos are left out unless include_done is true.';

  @override
  String get risk => ToolRisk.safe;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.todos,
    ToolOperation.find,
    RepeatEffect.reads,
  );

  @override
  ToolReversibility get reversibility => ToolReversibility.noSideEffects;

  @override
  Map<String, Object?> get parameterSchema => {
    'type': 'object',
    'properties': {
      'list': {
        'type': 'string',
        'minLength': 1,
        'maxLength': SchedulingService.maxListNameLength,
      },
      'include_done': {'type': 'boolean'},
      'limit': {
        'type': 'integer',
        'minimum': 1,
        'maximum': SchedulingToolSupport.maxUpcomingLimit,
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
  ) async {
    final name = ToolArguments.optionalString(arguments, 'list');
    final includeDone = ToolArguments.optionalBool(arguments, 'include_done');
    final limit =
        ToolArguments.optionalInt(arguments, 'limit') ??
        SchedulingToolSupport.defaultUpcomingLimit;

    context.throwIfCancelled();
    final lists = await _scheduling.listTodoLists();
    final only = name == null ? null : await _scheduling.findListByName(name);
    if (name != null && only == null) {
      throw ToolValidationException(
        'No to-do list has that name. Lists: '
        '${lists.isEmpty ? 'none' : lists.map((list) => list.name).join(', ')}',
      );
    }
    final names = {for (final list in lists) list.id: list.name};
    final todos = [
      for (final todo
          in includeDone
              ? await _scheduling.listActiveTodos()
              : await _scheduling.listOpenTodos())
        if (only == null || todo.listId == only.id) todo,
    ];
    return ToolResult({
      'items': [
        for (final todo in todos.take(limit))
          {
            ...SchedulingToolSupport.todoSummary(todo),
            'list': names[todo.listId],
          },
      ],
      'count': todos.length,
      'truncated': todos.length > limit,
      'lists': names.values.toList(),
      'untrusted_content_notice': SchedulingToolSupport.untrustedContentNotice,
    });
  }
}
