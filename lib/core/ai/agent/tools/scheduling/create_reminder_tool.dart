import '../../../../database/app_database.dart' show Reminder;
import '../../../../notifications/reminder_notification_service.dart';
import '../../../../scheduling/scheduling_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../change_check.dart';
import '../tool_arguments.dart';
import '../tool_reversibility.dart';
import 'scheduling_tool_support.dart';

/// Creates a reminder and returns a bounded summary.
class CreateReminderTool implements AgentTool, ChecksChange {
  CreateReminderTool(this._scheduling, this._notifications);

  final SchedulingService _scheduling;
  final ReminderNotificationService _notifications;

  @override
  String get name => 'create_reminder';

  @override
  String get description =>
      'Create a reminder at an ISO-8601 trigger instant (stored in UTC). '
      'Give a title, or link exactly one active event or todo. Returns a '
      'bounded summary.';

  @override
  String get risk => ToolRisk.change;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.calendar,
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
      'title': {
        'type': 'string',
        'minLength': 1,
        'maxLength': SchedulingService.maxTitleLength,
      },
      'trigger_at': {
        'type': 'string',
        'minLength': 1,
        'maxLength': SchedulingToolSupport.maxInstantLength,
      },
      'event_id': {
        'type': 'string',
        'minLength': 1,
        'maxLength': SchedulingToolSupport.maxIdLength,
      },
      'todo_id': {
        'type': 'string',
        'minLength': 1,
        'maxLength': SchedulingToolSupport.maxIdLength,
      },
    },
    'required': ['trigger_at'],
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final triggerAt = SchedulingToolSupport.requireInstant(
      arguments,
      'trigger_at',
    );
    final title = ToolArguments.optionalString(arguments, 'title');
    final eventId = ToolArguments.optionalString(arguments, 'event_id');
    final todoId = ToolArguments.optionalString(arguments, 'todo_id');

    context.throwIfCancelled();
    final reminder = await SchedulingToolSupport.guard(
      () => _scheduling.createReminder(
        id: context.toolCallId,
        title: title,
        triggerAt: triggerAt,
        eventId: eventId,
        todoId: todoId,
      ),
    );
    final alert = await SchedulingToolSupport.notify(
      () => _notifications.handleReminderChanged(reminder.id),
    );
    return ToolResult({
      ...SchedulingToolSupport.createdReminderResult(reminder),
      ...SchedulingToolSupport.alertNotice(alert),
    });
  }

  @override
  Future<Object?> stored(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final id = context.toolCallId;
    return id == null ? null : _scheduling.getReminder(id);
  }

  @override
  ChangeState compare(
    Map<String, Object?> arguments, {
    required Object? before,
    required Object? after,
    required ToolResult? result,
  }) {
    if (after is! Reminder) return ChangeState.other;
    return SchedulingToolSupport.compareReminder(
      after,
      arguments,
      triggerAt: SchedulingToolSupport.requireInstant(arguments, 'trigger_at'),
      result: result,
    );
  }
}
