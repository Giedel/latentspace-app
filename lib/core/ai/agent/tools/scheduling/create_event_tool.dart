import '../../../../scheduling/scheduling_service.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../tool_arguments.dart';
import '../tool_reversibility.dart';
import 'scheduling_tool_support.dart';

/// Creates an event and returns a bounded summary.
class CreateEventTool implements AgentTool {
  CreateEventTool(this._scheduling);

  final SchedulingService _scheduling;

  @override
  String get name => 'create_event';

  @override
  String get description =>
      'Create a calendar event. Instants are ISO-8601 date-times and are '
      'stored in UTC. An optional iCalendar recurrence rule (for example '
      'FREQ=WEEKLY;BYDAY=MO) repeats it. Returns a bounded summary.';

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
    final startAt = SchedulingToolSupport.requireInstant(arguments, 'start_at');
    final endAt = SchedulingToolSupport.requireInstant(arguments, 'end_at');
    final description = ToolArguments.optionalString(arguments, 'description');
    final location = ToolArguments.optionalString(arguments, 'location');
    final recurrenceRule = ToolArguments.optionalString(
      arguments,
      'recurrence_rule',
    );

    context.throwIfCancelled();
    final event = await SchedulingToolSupport.guard(
      () => _scheduling.createEvent(
        title: title,
        description: description,
        location: location,
        startAt: startAt,
        endAt: endAt,
        recurrenceRule: recurrenceRule,
      ),
    );
    return ToolResult(SchedulingToolSupport.createdEventResult(event));
  }
}
