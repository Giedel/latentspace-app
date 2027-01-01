import '../../../../scheduling/scheduling_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';
import 'scheduling_tool_support.dart';

/// Reads one active todo with bounded details and its state.
class ReadTodoTool implements AgentTool {
  ReadTodoTool(this._scheduling);

  final SchedulingService _scheduling;

  @override
  String get name => 'read_todo';

  @override
  String get description =>
      'Read one active todo by id. Returns its bounded details, due instant '
      'and completion instant.';

  @override
  String get risk => ToolRisk.safe;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.todos,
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
    final todo = await _scheduling.getTodo(id);
    if (todo == null) {
      throw const ToolExecutionException('Todo not found or no longer active');
    }
    return ToolResult(SchedulingToolSupport.todoDetail(todo));
  }
}
