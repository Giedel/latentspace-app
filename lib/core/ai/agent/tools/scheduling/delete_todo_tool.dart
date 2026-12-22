import '../../../../scheduling/scheduling_service.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';
import 'scheduling_tool_support.dart';

/// Soft-deletes an active todo and its linked reminders.
class DeleteTodoTool implements AgentTool {
  DeleteTodoTool(this._scheduling);

  final SchedulingService _scheduling;

  @override
  String get name => 'delete_todo';

  @override
  String get description =>
      'Soft-delete an active todo by id. Linked reminders are disabled too. '
      'The todo stays stored and recoverable; this tool never permanently '
      'deletes it.';

  @override
  String get risk => ToolRisk.destructive;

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
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final id = SchedulingToolSupport.requireId(arguments);
    final todo = await _scheduling.getTodo(id);
    if (todo == null) {
      throw const ToolExecutionException('Todo not found or no longer active');
    }

    context.throwIfCancelled();
    await SchedulingToolSupport.guard(() => _scheduling.deleteTodo(id));
    return ToolResult(SchedulingToolSupport.deletedTodoResult(todo));
  }
}
