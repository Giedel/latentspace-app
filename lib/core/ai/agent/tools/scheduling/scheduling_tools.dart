import '../../../../scheduling/scheduling_service.dart';
import '../agent_tool.dart';
import 'complete_todo_tool.dart';
import 'create_event_tool.dart';
import 'create_reminder_tool.dart';
import 'create_todo_tool.dart';
import 'delete_event_tool.dart';
import 'delete_reminder_tool.dart';
import 'delete_todo_tool.dart';
import 'list_upcoming_tool.dart';
import 'read_event_tool.dart';
import 'read_reminder_tool.dart';
import 'read_todo_tool.dart';
import 'update_event_tool.dart';
import 'update_reminder_tool.dart';
import 'update_todo_tool.dart';

/// Builds the Scheduling tools currently exposed to the agent.
List<AgentTool> createSchedulingTools(SchedulingService schedulingService) => [
  ListUpcomingTool(schedulingService),
  ReadEventTool(schedulingService),
  ReadReminderTool(schedulingService),
  ReadTodoTool(schedulingService),
  CreateEventTool(schedulingService),
  UpdateEventTool(schedulingService),
  DeleteEventTool(schedulingService),
  CreateReminderTool(schedulingService),
  UpdateReminderTool(schedulingService),
  DeleteReminderTool(schedulingService),
  CreateTodoTool(schedulingService),
  UpdateTodoTool(schedulingService),
  CompleteTodoTool(schedulingService),
  DeleteTodoTool(schedulingService),
];
