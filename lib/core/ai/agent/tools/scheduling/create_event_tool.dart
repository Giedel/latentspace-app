import '../../../../notifications/reminder_notification_service.dart';
import '../../../../scheduling/scheduling_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../change_check.dart';
import '../tool_arguments.dart';
import '../tool_reversibility.dart';
import 'scheduling_tool_support.dart';

/// Creates an event and returns a bounded summary.
class CreateEventTool implements AgentTool, ChecksChange {
  CreateEventTool(this._scheduling, this._notifications);

  final SchedulingService _scheduling;
  final ReminderNotificationService _notifications;

  @override
  String get name => 'create_event';

  @override
  String get description =>
      'Create a calendar event. Instants are ISO-8601 date-times and are '
      'stored in UTC. An optional iCalendar recurrence rule (for example '
      'FREQ=WEEKLY;BYDAY=MO) repeats it. With all_day, start_at and end_at '
      'are its first and last date. remind_minutes_before adds a reminder; '
      'for a whole day it counts from 09:00. Returns a bounded summary.';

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
      'description': {
        'type': 'string',
        'maxLength': SchedulingToolSupport.maxWriteTextLength,
      },
      'location': {
        'type': 'string',
        'maxLength': SchedulingToolSupport.maxWriteTextLength,
      },
      'start_at': {
        'type': 'string',
        'minLength': 1,
        'maxLength': SchedulingToolSupport.maxInstantLength,
      },
      'end_at': {
        'type': 'string',
        'minLength': 1,
        'maxLength': SchedulingToolSupport.maxInstantLength,
      },
      'recurrence_rule': {
        'type': 'string',
        'minLength': 1,
        'maxLength': SchedulingToolSupport.maxRecurrenceRuleLength,
      },
      ...SchedulingToolSupport.eventDetailProperties,
    },
    'required': ['title', 'start_at', 'end_at'],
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
    final (:startAt, :endAt, :allDay) = _timesIn(arguments);
    final description = ToolArguments.optionalString(arguments, 'description');
    final location = ToolArguments.optionalString(arguments, 'location');
    final recurrenceRule = ToolArguments.optionalString(
      arguments,
      'recurrence_rule',
    );

    final color = SchedulingToolSupport.optionalColor(arguments);
    final reminderLead = SchedulingToolSupport.optionalLead(arguments);

    context.throwIfCancelled();
    final event = await SchedulingToolSupport.guard(
      () => _scheduling.createEvent(
        id: context.toolCallId,
        title: title,
        description: description,
        location: location,
        startAt: startAt,
        endAt: endAt,
        recurrenceRule: recurrenceRule,
        allDay: allDay,
        color: color,
        reminderLead: reminderLead,
      ),
    );
    return ToolResult({
      ...SchedulingToolSupport.createdEventResult(event),
      if (reminderLead != null)
        ...await SchedulingToolSupport.eventReminderResult(
          event.id,
          _scheduling,
          _notifications,
        ),
    });
  }

  @override
  Future<Object?> stored(ToolContext context, Map<String, Object?> arguments) =>
      SchedulingToolSupport.storedEvent(context.toolCallId, _scheduling);

  @override
  ChangeState compare(
    Map<String, Object?> arguments, {
    required Object? before,
    required Object? after,
    required ToolResult? result,
  }) {
    if (after is! StoredEvent) return ChangeState.other;
    final (:startAt, :endAt, :allDay) = _timesIn(arguments);
    return SchedulingToolSupport.compareEvent(
      after,
      arguments,
      startAt: startAt,
      endAt: endAt,
      allDay: allDay,
      result: result,
    );
  }

  ({DateTime startAt, DateTime endAt, bool allDay}) _timesIn(
    Map<String, Object?> arguments,
  ) => (
    startAt: SchedulingToolSupport.requireInstant(arguments, 'start_at'),
    endAt: SchedulingToolSupport.requireInstant(arguments, 'end_at'),
    allDay:
        SchedulingToolSupport.optionalAllDay(arguments) ??
        (SchedulingToolSupport.isDateOnly(arguments['start_at']) &&
            SchedulingToolSupport.isDateOnly(arguments['end_at'])),
  );
}
