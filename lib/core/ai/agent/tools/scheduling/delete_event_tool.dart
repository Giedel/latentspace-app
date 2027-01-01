import '../../../../notifications/reminder_notification_service.dart';
import '../../../../scheduling/scheduling_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../change_check.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';
import 'scheduling_tool_support.dart';

/// Soft-deletes an active event and its linked reminders.
class DeleteEventTool
    implements AgentTool, ChecksChange, NamesTarget, FindsTarget {
  DeleteEventTool(this._scheduling, this._notifications);

  final SchedulingService _scheduling;
  final ReminderNotificationService _notifications;

  @override
  String get name => 'delete_event';

  @override
  String get description =>
      'Soft-delete an active event by id. Linked reminders are disabled too. '
      'The event stays stored and recoverable; this tool never permanently '
      'deletes it.';

  @override
  String get risk => ToolRisk.destructive;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.calendar,
    ToolOperation.delete,
    RepeatEffect.sets,
  );

  @override
  ToolReversibility get reversibility =>
      ToolReversibility.conditionallyReversible;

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
  Future<String?> targetName(Map<String, Object?> arguments) async {
    final event = await _scheduling.getEvent('${arguments['id']}');
    return event == null ? null : SchedulingToolSupport.eventLabel(event);
  }

  @override
  Future<TargetMatches> findTargets(String words) async =>
      SchedulingToolSupport.eventTargets(await _scheduling.findEvents(words));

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

    context.throwIfCancelled();
    await SchedulingToolSupport.guard(() => _scheduling.deleteEvent(id));
    // The linked reminders were disabled with the event, so the platform
    // state is re-derived instead of tracking each reminder id.
    await SchedulingToolSupport.notify(_notifications.reconcile);
    return ToolResult(SchedulingToolSupport.deletedEventResult(event));
  }

  @override
  Future<Object?> stored(ToolContext context, Map<String, Object?> arguments) =>
      _scheduling.getEvent(SchedulingToolSupport.requireId(arguments));

  @override
  ChangeState compare(
    Map<String, Object?> arguments, {
    required Object? before,
    required Object? after,
    required ToolResult? result,
  }) => deletedState(before, after);
}
