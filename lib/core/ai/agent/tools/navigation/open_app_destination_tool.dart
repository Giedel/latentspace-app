import '../../../../database/repositories/agent_task_repository.dart';
import '../../../../navigation/app_navigation_gateway.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../agent_tool.dart';
import '../tool_arguments.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';

/// Opens one approved application destination through the existing UI.
///
/// The tool accepts only the fixed destination enum and an existing task id
/// for Task Detail. It cannot open arbitrary routes, pass arguments to pages,
/// or modify domain data. All calls still pass through the standard executor
/// and permission policy.
class OpenAppDestinationTool implements AgentTool {
  OpenAppDestinationTool(this._gateway, this._tasks);

  final AppNavigationGateway _gateway;
  final AgentTaskRepository _tasks;

  static const Map<String, ApplicationDestinationId> _destinationArgs = {
    'home': ApplicationDestinationId.home,
    'calendar': ApplicationDestinationId.calendar,
    'notes': ApplicationDestinationId.notes,
    'todos': ApplicationDestinationId.todos,
    'finances': ApplicationDestinationId.finances,
    'settings': ApplicationDestinationId.settings,
    'memory': ApplicationDestinationId.memory,
    'task_history': ApplicationDestinationId.taskHistory,
    'task_detail': ApplicationDestinationId.taskDetail,
    // Former names, which users and older chats still use.
    'planner': ApplicationDestinationId.calendar,
    'library': ApplicationDestinationId.notes,
  };

  @override
  String get name => 'open_app_destination';

  @override
  String get description =>
      'Open a supported application page (Home, Calendar, Notes, To-dos, Finances, '
      'Settings, Memory, Assistant activity, or Task Detail for an existing task id). '
      'Navigation only changes the visible page; it never edits data.';

  @override
  String get risk => 'safe';

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.navigation,
    ToolOperation.navigate,
    RepeatEffect.sets,
  );

  @override
  ToolReversibility get reversibility => ToolReversibility.noSideEffects;

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Map<String, Object?> get parameterSchema => {
    'type': 'object',
    'properties': {
      'destination': {'type': 'string', 'enum': _destinationArgs.keys.toList()},
      'task_id': {'type': 'string', 'minLength': 1, 'maxLength': 128},
    },
    'required': ['destination'],
    'additionalProperties': false,
  };

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    context.throwIfCancelled();
    final rawDestination = ToolArguments.requireString(
      arguments,
      'destination',
    );
    final destination = _parseDestination(rawDestination);
    if (destination == null) {
      throw const ToolValidationException('Unknown application destination');
    }

    final taskId = ToolArguments.optionalString(arguments, 'task_id');
    if (destination == ApplicationDestinationId.taskDetail) {
      final id = taskId?.trim();
      if (id == null || id.isEmpty) {
        throw const ToolValidationException(
          'Task Detail requires an existing task_id',
        );
      }
      final task = await _tasks.findById(id);
      if (task == null) {
        throw const ToolValidationException('No existing task matches task_id');
      }
    } else if (taskId != null && taskId.trim().isNotEmpty) {
      throw const ToolValidationException(
        'task_id is only accepted for Task Detail',
      );
    }

    context.throwIfCancelled();
    final result = await _gateway.openDestination(
      destination,
      taskId: destination == ApplicationDestinationId.taskDetail
          ? taskId
          : null,
    );
    if (!result.isOpened) {
      if (result.outcome == AppNavigationOutcome.invalidTaskId) {
        throw ToolValidationException(result.message);
      }
      throw ToolExecutionException(result.message);
    }
    final destinationArg = _destinationArgs.entries
        .firstWhere((entry) => entry.value == destination)
        .key;
    return ToolResult({
      'destination': destinationArg,
      if (destination == ApplicationDestinationId.taskDetail) 'task_id': taskId,
      'opened': true,
    });
  }

  ApplicationDestinationId? _parseDestination(String value) {
    return _destinationArgs[value];
  }
}
