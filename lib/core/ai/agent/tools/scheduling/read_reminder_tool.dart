import '../../../../scheduling/scheduling_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';
import 'scheduling_tool_support.dart';

/// Reads one active reminder with its parent links.
class ReadReminderTool implements AgentTool {
  ReadReminderTool(this._scheduling);

  final SchedulingService _scheduling;

  @override
  String get name => 'read_reminder';

  @override
  String get description =>
      'Read one active reminder by id. Returns its trigger instant, linked '
      'event or todo id, and delivery state.';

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
    final reminder = await _scheduling.getReminder(id);
    if (reminder == null) {
      throw const ToolExecutionException(
        'Reminder not found or no longer active',
      );
    }
    return ToolResult(SchedulingToolSupport.reminderDetail(reminder));
  }
}
