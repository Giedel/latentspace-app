import '../../../../notifications/reminder_notification_service.dart';
import '../../../../scheduling/scheduling_service.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../tool_arguments.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';
import 'scheduling_tool_support.dart';

/// Updates an active event and returns a bounded summary.
class UpdateEventTool implements AgentTool, FindsTarget {
  UpdateEventTool(this._scheduling, this._notifications);

  final SchedulingService _scheduling;
  final ReminderNotificationService _notifications;

  @override
  String get name => 'update_event';

  @override
  String get description =>
      'Update an active event by id. Supply at least one field. Omitted '
      'fields stay unchanged, and an optional field cannot be cleared. '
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
    final startAt = SchedulingToolSupport.optionalInstant(
      arguments,
      'start_at',
      dayOf: existing?.startAt,
    );
    final endAt = SchedulingToolSupport.optionalInstant(
      arguments,
      'end_at',
      dayOf: startAt ?? existing?.endAt,
    );
    final recurrenceRule = ToolArguments.optionalString(
      arguments,
      'recurrence_rule',
    );
    if (title == null &&
        description == null &&
        location == null &&
        startAt == null &&
        endAt == null &&
        recurrenceRule == null) {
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
        // With a new start, repeating the old end is not a wish to change it.
        endAt: startAt != null && endAt?.toUtc() == existing.endAt.toUtc()
            ? null
            : endAt,
        recurrenceRule: recurrenceRule,
      ),
    );
    // A reminder linked to this event may show the old title, so the platform
    // notifications are re-derived after the update.
    await SchedulingToolSupport.notify(_notifications.reconcile);
    return ToolResult(SchedulingToolSupport.updatedEventResult(event));
  }
}
