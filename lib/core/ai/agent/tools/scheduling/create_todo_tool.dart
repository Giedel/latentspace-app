import '../../../../scheduling/scheduling_service.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../tool_arguments.dart';
import '../tool_reversibility.dart';
import 'scheduling_tool_support.dart';

/// Creates a todo and returns a bounded summary.
class CreateTodoTool implements AgentTool {
  CreateTodoTool(this._scheduling);

  final SchedulingService _scheduling;

  @override
  String get name => 'create_todo';

  @override
  String get description =>
      'Create a todo with an optional due instant (ISO-8601, stored in UTC). '
      'Returns a bounded summary.';

  @override
  String get risk => ToolRisk.destructive;

  @override
  ToolReversibility get reversibility =>
      ToolReversibility.conditionallyReversible;

  @override
  Map<String, Object?> get parameterSchema => {
    'type': 'object',
    'properties': {
      'title': {
        'type': 'string',
        'minLength': 1,
        'maxLength': SchedulingService.maxTitleLength,
      },
      'details': {
        'type': 'string',
        'maxLength': SchedulingToolSupport.maxWriteTextLength,
      },
      'due_at': {
        'type': 'string',
        'minLength': 1,
        'maxLength': SchedulingToolSupport.maxInstantLength,
      },
    },
    'required': ['title'],
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final title = ToolArguments.requireString(arguments, 'title');
    final details = ToolArguments.optionalString(arguments, 'details');
    final dueAt = SchedulingToolSupport.optionalInstant(arguments, 'due_at');

    context.throwIfCancelled();
    final todo = await SchedulingToolSupport.guard(
      () =>
          _scheduling.createTodo(title: title, details: details, dueAt: dueAt),
    );
    return ToolResult(SchedulingToolSupport.createdTodoResult(todo));
  }
}
