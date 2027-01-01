import '../../../../scheduling/scheduling_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../tool_arguments.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';
import 'scheduling_tool_support.dart';

/// Lists the bounded upcoming agenda across events, reminders and todos.
class ListUpcomingTool implements AgentTool {
  ListUpcomingTool(this._scheduling);

  final SchedulingService _scheduling;

  @override
  String get name => 'list_upcoming';

  @override
  String get description =>
      'Show the schedule and to-do list: events, reminders and open to-dos. '
      'Covers at most 90 days. Times are UTC.';

  @override
  String get risk => ToolRisk.safe;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.calendar,
    ToolOperation.find,
    RepeatEffect.reads,
    isCommon: true,
  );

  @override
  ToolReversibility get reversibility => ToolReversibility.noSideEffects;

  @override
  Map<String, Object?> get parameterSchema => {
    'type': 'object',
    'properties': {
      'from': {
        'type': 'string',
        'minLength': 1,
        'maxLength': SchedulingToolSupport.maxInstantLength,
      },
      'to': {
        'type': 'string',
        'minLength': 1,
        'maxLength': SchedulingToolSupport.maxInstantLength,
      },
      'limit': {
        'type': 'integer',
        'minimum': 1,
        'maximum': SchedulingToolSupport.maxUpcomingLimit,
      },
    },
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final from = SchedulingToolSupport.optionalInstant(arguments, 'from');
    final to = SchedulingToolSupport.optionalEnd(arguments, 'to');
    if (from != null && to != null && !to.isAfter(from)) {
      throw const ToolValidationException('to must be after from');
    }
    final limit =
        ToolArguments.optionalInt(arguments, 'limit') ??
        SchedulingToolSupport.defaultUpcomingLimit;

    final items = await SchedulingToolSupport.guard(
      () => _scheduling.getUpcoming(from: from, to: to, limit: limit),
    );
    // They have no time to list them by, so without this nobody could see them.
    final undated = [
      for (final todo in await _scheduling.listOpenTodos())
        if (todo.dueAt == null) todo,
    ];
    return ToolResult(
      SchedulingToolSupport.upcomingResult(
        items,
        undatedTodos: undated.take(limit).toList(),
      ),
    );
  }
}
