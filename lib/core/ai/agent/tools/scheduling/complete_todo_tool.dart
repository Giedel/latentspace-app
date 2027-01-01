import '../../../../database/app_database.dart' show TodoItem;
import '../../../../notifications/reminder_notification_service.dart';
import '../../../../scheduling/scheduling_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../change_check.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';
import 'scheduling_tool_support.dart';

/// Marks an active todo done and disables its linked reminders.
class CompleteTodoTool implements AgentTool, ChecksChange, FindsTarget {
  CompleteTodoTool(this._scheduling, this._notifications);

  final SchedulingService _scheduling;
  final ReminderNotificationService _notifications;

  @override
  String get name => 'complete_todo';

  @override
  String get description =>
      'Mark an active todo as completed by id. Linked reminders are disabled '
      'too. Returns a bounded summary.';

  @override
  String get risk => ToolRisk.change;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.todos,
    ToolOperation.complete,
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
  Future<TargetMatches> findTargets(String words) async =>
      SchedulingToolSupport.todoTargets(await _scheduling.findTodos(words));

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final id = SchedulingToolSupport.requireId(arguments);
    final existing = await _scheduling.getTodo(id);
    if (existing == null) {
      throw const ToolExecutionException('Todo not found or no longer active');
    }

    context.throwIfCancelled();
    final todo = await SchedulingToolSupport.guard(
      () => _scheduling.completeTodo(id),
    );
    // The linked reminders were disabled with the todo, so the platform
    // state is re-derived instead of tracking each reminder id.
    await SchedulingToolSupport.notify(_notifications.reconcile);
    return ToolResult(SchedulingToolSupport.completedTodoResult(todo));
  }

  @override
  Future<Object?> stored(ToolContext context, Map<String, Object?> arguments) =>
      _scheduling.getTodo(SchedulingToolSupport.requireId(arguments));

  @override
  ChangeState compare(
    Map<String, Object?> arguments, {
    required Object? before,
    required Object? after,
    required ToolResult? result,
  }) => ChangeState.of(
    isAsRequested: after is TodoItem && after.completedAt != null,
  );
}
