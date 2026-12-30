import '../../../../notifications/reminder_notification_service.dart';
import '../../../../scheduling/scheduling_service.dart';
import '../agent_tool.dart';
import 'complete_todo_tool.dart';
import 'create_event_tool.dart';
import 'create_reminder_tool.dart';
import 'create_todo_list_tool.dart';
import 'create_todo_tool.dart';
import 'delete_event_tool.dart';
import 'delete_reminder_tool.dart';
import 'delete_todo_list_tool.dart';
import 'delete_todo_tool.dart';
import 'list_todos_tool.dart';
import 'list_upcoming_tool.dart';
import 'read_event_tool.dart';
import 'read_reminder_tool.dart';
import 'read_todo_tool.dart';
import 'rename_todo_list_tool.dart';
import 'update_event_tool.dart';
import 'update_reminder_tool.dart';
import 'update_todo_tool.dart';

/// Builds the Scheduling tools currently exposed to the agent.
///
/// [notifications] is called after every reminder mutation and after the
/// parent operations that disable linked reminders.
List<AgentTool> createSchedulingTools(
  SchedulingService schedulingService,
  ReminderNotificationService notifications,
) => [
  ListUpcomingTool(schedulingService),
  ReadEventTool(schedulingService),
  ReadReminderTool(schedulingService),
  ReadTodoTool(schedulingService),
  CreateEventTool(schedulingService, notifications),
  UpdateEventTool(schedulingService, notifications),
  DeleteEventTool(schedulingService, notifications),
  CreateReminderTool(schedulingService, notifications),
  UpdateReminderTool(schedulingService, notifications),
  DeleteReminderTool(schedulingService, notifications),
  CreateTodoTool(schedulingService),
  UpdateTodoTool(schedulingService, notifications),
  CompleteTodoTool(schedulingService, notifications),
  DeleteTodoTool(schedulingService, notifications),
  ListTodosTool(schedulingService),
  CreateTodoListTool(schedulingService),
  RenameTodoListTool(schedulingService),
  DeleteTodoListTool(schedulingService),
];
