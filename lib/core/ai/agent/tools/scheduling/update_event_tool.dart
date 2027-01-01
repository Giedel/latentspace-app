import '../../../../database/app_database.dart' show ScheduleEvent;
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

/// Updates an active event and returns a bounded summary.
class UpdateEventTool
    implements AgentTool, ChecksChange, FindsTarget, KeepsDay {
  UpdateEventTool(this._scheduling, this._notifications);

  final SchedulingService _scheduling;
  final ReminderNotificationService _notifications;

  @override
  String get name => 'update_event';

  @override
  String get description =>
      'Update an active event by id. Supply at least one field. Omitted '
      'fields stay unchanged, and an optional field cannot be cleared. '
      'With all_day, start_at and end_at are its first and last date. '
      'remind_minutes_before sets its reminder. Returns a bounded summary.';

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
    'required': ['id'],
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<TargetMatches> findTargets(String words) async =>
      SchedulingToolSupport.eventTargets(await _scheduling.findEvents(words));

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final id = SchedulingToolSupport.requireId(arguments);
    final title = ToolArguments.optionalString(arguments, 'title');
    final description = ToolArguments.optionalString(arguments, 'description');
    final location = ToolArguments.optionalString(arguments, 'location');
    final existing = await _scheduling.getEvent(id);
    final (:startAt, :endAt, :allDay) = _timesIn(arguments, existing);
    final recurrenceRule = ToolArguments.optionalString(
      arguments,
      'recurrence_rule',
    );
    final color = SchedulingToolSupport.optionalColor(arguments);
    final reminderLead = SchedulingToolSupport.optionalLead(arguments);
    if (title == null &&
        description == null &&
        location == null &&
        startAt == null &&
        endAt == null &&
        recurrenceRule == null &&
        color == null &&
        reminderLead == null &&
        allDay == null) {
      throw const ToolValidationException(
        'At least one field must be provided',
      );
    }

    if (existing == null) {
      throw const ToolExecutionException('Event not found or no longer active');
    }

    context.throwIfCancelled();
    final event = await SchedulingToolSupport.guard(
      () => _scheduling.updateEvent(
        id,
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
    // A reminder linked to this event may show the old title, so the platform
    // notifications are re-derived after the update.
    await SchedulingToolSupport.notify(_notifications.reconcile);
    return ToolResult({
      ...SchedulingToolSupport.updatedEventResult(event),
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
      SchedulingToolSupport.storedEvent(
        SchedulingToolSupport.requireId(arguments),
        _scheduling,
      );

  @override
  ChangeState compare(
    Map<String, Object?> arguments, {
    required Object? before,
    required Object? after,
    required ToolResult? result,
  }) {
    if (after is! StoredEvent || before is! StoredEvent) {
      return ChangeState.other;
    }
    final (:startAt, :endAt, :allDay) = _timesIn(arguments, before.event);
    return SchedulingToolSupport.compareEvent(
      after,
      arguments,
      startAt: startAt,
      endAt: endAt,
      allDay: allDay,
      result: result,
    );
  }

  /// The times the call asks for. They depend on [existing], because a time
  /// alone keeps the day of the event.
  ({DateTime? startAt, DateTime? endAt, bool? allDay}) _timesIn(
    Map<String, Object?> arguments,
    ScheduleEvent? existing,
  ) {
    final startAt = SchedulingToolSupport.optionalInstant(
      arguments,
      'start_at',
      dayOf: existing == null
          ? null
          : SchedulingToolSupport.localStart(existing),
    );
    final oldEnd = existing == null
        ? null
        : SchedulingToolSupport.localEnd(existing);
    final endAt = SchedulingToolSupport.optionalInstant(
      arguments,
      'end_at',
      dayOf: startAt ?? oldEnd,
    );
    return (
      startAt: startAt,
      // With a new start, repeating the old end is not a wish to change it.
      endAt: startAt != null && endAt?.toUtc() == oldEnd?.toUtc()
          ? null
          : endAt,
      // "Move it to 3 PM" gives a whole-day event a time.
      allDay:
          SchedulingToolSupport.optionalAllDay(arguments) ??
          (existing != null &&
                  existing.allDay &&
                  startAt != null &&
                  !SchedulingToolSupport.isDateOnly(arguments['start_at'])
              ? false
              : null),
    );
  }
}
