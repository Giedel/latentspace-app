import '../../../../notifications/reminder_notification_service.dart';
import '../../../../scheduling/scheduling_service.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../tool_arguments.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';
import 'scheduling_tool_support.dart';

/// Updates an active todo and returns a bounded summary.
class UpdateTodoTool implements AgentTool, FindsTarget {
  UpdateTodoTool(this._scheduling, this._notifications);

  final SchedulingService _scheduling;
  final ReminderNotificationService _notifications;

  @override
  String get name => 'update_todo';

  @override
  String get description =>
      'Update an active todo by id. Supply at least one field. Omitted fields '
      'stay unchanged, and the due instant cannot be cleared. list names the '
      'to-do list to move it to, which is created when it does not exist. '
      'Returns a bounded summary.';

  @override
  String get risk => ToolRisk.change;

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
      'list': {
        'type': 'string',
        'minLength': 1,
        'maxLength': SchedulingService.maxListNameLength,
      },
    },
    'required': ['id'],
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<TargetMatches> findTargets(String words) async =>
      SchedulingToolSupport.todoTargets(await _scheduling.findTodos(words));

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final id = SchedulingToolSupport.requireId(arguments);
    final title = ToolArguments.optionalString(arguments, 'title');
    final details = ToolArguments.optionalString(arguments, 'details');
    final dueAt = SchedulingToolSupport.optionalInstant(arguments, 'due_at');
    if (title == null &&
        details == null &&
        dueAt == null &&
        arguments['list'] == null) {
      throw const ToolValidationException(
        'At least one field must be provided',
      );
    }

    final existing = await _scheduling.getTodo(id);
    if (existing == null) {
      throw const ToolExecutionException('Todo not found or no longer active');
    }

    context.throwIfCancelled();
    final list = await SchedulingToolSupport.listNamed(arguments, _scheduling);
    final todo = await SchedulingToolSupport.guard(
      () => _scheduling.updateTodo(
        id,
        title: title,
        details: details,
        dueAt: dueAt,
        listId: list?.id,
      ),
    );
    // A reminder linked to this todo may show the old title, so the platform
    // notifications are re-derived after the update.
    await SchedulingToolSupport.notify(_notifications.reconcile);
    return ToolResult({
      ...SchedulingToolSupport.updatedTodoResult(todo),
      'list': ?list?.name,
    });
  }
}
