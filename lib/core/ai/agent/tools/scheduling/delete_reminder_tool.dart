import '../../../../notifications/reminder_notification_service.dart';
import '../../../../scheduling/scheduling_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../change_check.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';
import 'scheduling_tool_support.dart';

/// Soft-deletes an active reminder.
class DeleteReminderTool
    implements AgentTool, ChecksChange, NamesTarget, FindsTarget {
  DeleteReminderTool(this._scheduling, this._notifications);

  final SchedulingService _scheduling;
  final ReminderNotificationService _notifications;

  @override
  String get name => 'delete_reminder';

  @override
  String get description =>
      'Soft-delete an active reminder by id. The reminder stays stored and '
      'recoverable; this tool never permanently deletes it.';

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
    final reminder = await _scheduling.getReminder('${arguments['id']}');
    if (reminder == null) return null;
    return [
      ?reminder.title,
      SchedulingToolSupport.describeLocalTime(reminder.triggerAt),
    ].join(', ');
  }

  @override
  Future<TargetMatches> findTargets(String words) async =>
      SchedulingToolSupport.reminderTargets(
        await _scheduling.findReminders(words),
      );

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

    context.throwIfCancelled();
    await SchedulingToolSupport.guard(() => _scheduling.deleteReminder(id));
    await SchedulingToolSupport.notify(
      () => _notifications.handleReminderChanged(id),
    );
    return ToolResult(SchedulingToolSupport.deletedReminderResult(reminder));
  }

  @override
  Future<Object?> stored(ToolContext context, Map<String, Object?> arguments) =>
      _scheduling.getReminder(SchedulingToolSupport.requireId(arguments));

  @override
  ChangeState compare(
    Map<String, Object?> arguments, {
    required Object? before,
    required Object? after,
    required ToolResult? result,
  }) => deletedState(before, after);
}
