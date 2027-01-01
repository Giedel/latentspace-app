import '../../../../scheduling/scheduling_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';
import 'scheduling_tool_support.dart';

/// Reads one active event with bounded text.
class ReadEventTool implements AgentTool {
  ReadEventTool(this._scheduling);

  final SchedulingService _scheduling;

  @override
  String get name => 'read_event';

  @override
  String get description =>
      'Read one active event by id. Returns its bounded description and '
      'location, UTC instants and recurrence rule.';

  @override
  String get risk => ToolRisk.safe;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.calendar,
    ToolOperation.read,
    RepeatEffect.reads,
  );

  @override
  ToolReversibility get reversibility => ToolReversibility.noSideEffects;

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
    final event = await _scheduling.getEvent(id);
    if (event == null) {
      throw const ToolExecutionException('Event not found or no longer active');
    }
    return ToolResult(SchedulingToolSupport.eventDetail(event));
  }
}
