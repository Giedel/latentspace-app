import '../../../../database/app_database.dart' show Reminder;
import '../../../../notifications/reminder_notification_service.dart';
import '../../../../scheduling/scheduling_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../change_check.dart';
import '../tool_arguments.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';
import 'scheduling_tool_support.dart';

/// Updates an active reminder and returns a bounded summary.
class UpdateReminderTool
    implements AgentTool, ChecksChange, FindsTarget, KeepsDay {
  UpdateReminderTool(this._scheduling, this._notifications);

  final SchedulingService _scheduling;
  final ReminderNotificationService _notifications;

  @override
  String get name => 'update_reminder';

  @override
  String get description =>
      'Update an active reminder by id. Supply at least one field. Omitted '
      'fields stay unchanged. Returns a bounded summary.';

  @override
  String get risk => ToolRisk.change;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.calendar,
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
    'required': ['id'],
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<TargetMatches> findTargets(String words) async =>
      SchedulingToolSupport.reminderTargets(
        await _scheduling.findReminders(words),
      );

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final id = SchedulingToolSupport.requireId(arguments);
    final title = ToolArguments.optionalString(arguments, 'title');
    final existing = await _scheduling.getReminder(id);
    final triggerAt = SchedulingToolSupport.optionalInstant(
      arguments,
      'trigger_at',
      dayOf: existing?.triggerAt,
    );
    final eventId = ToolArguments.optionalString(arguments, 'event_id');
    final todoId = ToolArguments.optionalString(arguments, 'todo_id');
    if (title == null &&
        triggerAt == null &&
        eventId == null &&
        todoId == null) {
      throw const ToolValidationException(
        'At least one field must be provided',
      );
    }

    if (existing == null) {
      throw const ToolExecutionException(
        'Reminder not found or no longer active',
      );
    }

    context.throwIfCancelled();
    final reminder = await SchedulingToolSupport.guard(
      () => _scheduling.updateReminder(
        id,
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
      ...SchedulingToolSupport.updatedReminderResult(reminder),
      ...SchedulingToolSupport.alertNotice(alert),
    });
  }

  @override
  Future<Object?> stored(ToolContext context, Map<String, Object?> arguments) =>
      _scheduling.getReminder(SchedulingToolSupport.requireId(arguments));

  @override
  ChangeState compare(
    Map<String, Object?> arguments, {
    required Object? before,
    required Object? after,
    required ToolResult? result,
  }) {
    if (after is! Reminder || before is! Reminder) return ChangeState.other;
    return SchedulingToolSupport.compareReminder(
      after,
      arguments,
      triggerAt: SchedulingToolSupport.optionalInstant(
        arguments,
        'trigger_at',
        dayOf: before.triggerAt,
      ),
      result: result,
    );
  }
}
