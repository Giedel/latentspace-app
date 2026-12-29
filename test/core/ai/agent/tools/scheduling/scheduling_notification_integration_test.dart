import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/complete_todo_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/create_reminder_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/delete_event_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/delete_reminder_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/delete_todo_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/update_event_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/update_reminder_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/update_todo_tool.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/notifications/reminder_notification_service.dart';
import 'package:latentspace/core/scheduling/scheduling_service.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import '../../../../../helpers/test_database.dart';
import '../../../../notifications/fake_notification_gateway.dart';
import 'notification_test_support.dart';

void main() {
  late AppDatabase database;
  late SchedulingService service;
  late FakeNotificationGateway gateway;
  late ReminderNotificationService notifications;
  late DateTime now;
  late DateTime future;

  setUpAll(() {
    tzdata.initializeTimeZones();
  });

  setUp(() async {
    database = createTestDatabase();
    now = DateTime.utc(2026, 1, 1, 12);
    future = now.add(const Duration(hours: 1));
    service = SchedulingService(
      events: database.scheduleEventDao,
      reminders: database.reminderDao,
      todos: database.todoItemDao,
      clock: () => now,
    );
    gateway = FakeNotificationGateway();
    notifications = createTestNotificationService(
      database,
      clock: () => now,
      gateway: gateway,
    );
    await notifications.initialize();
  });

  tearDown(() async {
    await database.close();
  });

  int notificationId(String reminderId) =>
      ReminderNotificationService.notificationIdFor(reminderId);

  group('create_reminder', () {
    test('schedules the notification of the new reminder', () async {
      final result = await CreateReminderTool(service, notifications).execute(
        const ToolContext(),
        {'title': 'Call mom', 'trigger_at': future.toIso8601String()},
      );
      final id = result.toJson()['id']! as String;

      expect(gateway.scheduled.keys, contains(notificationId(id)));
    });

    test('tells the model when the reminder will not alert', () async {
      Future<Map<String, Object?>> create() async =>
          (await CreateReminderTool(service, notifications).execute(
            const ToolContext(),
            {'title': 'Call mom', 'trigger_at': future.toIso8601String()},
          )).toJson();

      expect(await create(), isNot(contains('alert')));

      gateway.permissionGranted = false;
      final result = await create();
      expect(result['created'], isTrue);
      expect(result['alert'], 'off');
      expect(result['alert_notice'], contains('turned off'));
    });

    test('explains that a past time cannot be used', () async {
      await expectLater(
        CreateReminderTool(service, notifications).execute(
          const ToolContext(),
          {'title': 'Late', 'trigger_at': now.toIso8601String()},
        ),
        throwsA(
          isA<ToolValidationException>().having(
            (e) => e.message,
            'message',
            contains('already passed'),
          ),
        ),
      );
    });

    test('never asks for permission on a fresh install', () async {
      gateway.permissionGranted = false;

      final result = await CreateReminderTool(service, notifications).execute(
        const ToolContext(),
        {'title': 'Call mom', 'trigger_at': future.toIso8601String()},
      );
      final id = result.toJson()['id']! as String;

      expect(gateway.permissionRequests, 0);
      expect(gateway.scheduled, isEmpty);
      expect(await service.getReminder(id), isNotNull);
    });

    test('a notification failure does not fail the written reminder', () async {
      gateway.scheduleError = StateError('platform unavailable');

      final result = await CreateReminderTool(service, notifications).execute(
        const ToolContext(),
        {'title': 'Call mom', 'trigger_at': future.toIso8601String()},
      );
      final id = result.toJson()['id']! as String;

      expect(await service.getReminder(id), isNotNull);
    });
  });

  group('update_reminder', () {
    test('reschedules the notification of the updated reminder', () async {
      final reminder = await service.createReminder(
        title: 'Old',
        triggerAt: future,
      );
      await notifications.handleReminderChanged(reminder.id);
      final later = future.add(const Duration(hours: 2));

      await UpdateReminderTool(service, notifications).execute(
        const ToolContext(),
        {'id': reminder.id, 'trigger_at': later.toIso8601String()},
      );

      expect(gateway.scheduled, hasLength(1));
      expect(gateway.scheduled.values.single.triggerAt, later);
    });
  });

  group('delete_reminder', () {
    test('cancels the notification of the deleted reminder', () async {
      final result = await CreateReminderTool(service, notifications).execute(
        const ToolContext(),
        {'title': 'Temp', 'trigger_at': future.toIso8601String()},
      );
      final id = result.toJson()['id']! as String;
      expect(gateway.scheduled, hasLength(1));

      await DeleteReminderTool(
        service,
        notifications,
      ).execute(const ToolContext(), {'id': id});

      expect(gateway.scheduled, isEmpty);
      expect(gateway.cancelled, contains(notificationId(id)));
    });
  });

  group('update_event', () {
    test('refreshes the title of a linked reminder notification', () async {
      final event = await service.createEvent(
        title: 'Old title',
        startAt: future,
        endAt: future.add(const Duration(hours: 1)),
      );
      final reminder = await service.createReminder(
        triggerAt: future,
        eventId: event.id,
      );
      await notifications.handleReminderChanged(reminder.id);
      expect(gateway.scheduled.values.single.title, 'Old title');

      await UpdateEventTool(
        service,
        notifications,
      ).execute(const ToolContext(), {'id': event.id, 'title': 'New title'});

      expect(gateway.scheduled.values.single.title, 'New title');
    });
  });

  group('update_todo', () {
    test('refreshes the title of a linked reminder notification', () async {
      final todo = await service.createTodo(title: 'Old title');
      final reminder = await service.createReminder(
        triggerAt: future,
        todoId: todo.id,
      );
      await notifications.handleReminderChanged(reminder.id);
      expect(gateway.scheduled.values.single.title, 'Old title');

      await UpdateTodoTool(
        service,
        notifications,
      ).execute(const ToolContext(), {'id': todo.id, 'title': 'New title'});

      expect(gateway.scheduled.values.single.title, 'New title');
    });
  });

  group('delete_event', () {
    test('cancels the notifications of the linked reminders', () async {
      final event = await service.createEvent(
        title: 'Dentist',
        startAt: future,
        endAt: future.add(const Duration(hours: 1)),
      );
      final reminder = await service.createReminder(
        triggerAt: future,
        eventId: event.id,
      );
      await notifications.handleReminderChanged(reminder.id);
      expect(gateway.scheduled, hasLength(1));

      await DeleteEventTool(
        service,
        notifications,
      ).execute(const ToolContext(), {'id': event.id});

      expect(gateway.scheduled, isEmpty);
    });
  });

  group('complete_todo', () {
    test('cancels the notifications of the linked reminders', () async {
      final todo = await service.createTodo(title: 'Groceries');
      final reminder = await service.createReminder(
        triggerAt: future,
        todoId: todo.id,
      );
      await notifications.handleReminderChanged(reminder.id);
      expect(gateway.scheduled, hasLength(1));

      await CompleteTodoTool(
        service,
        notifications,
      ).execute(const ToolContext(), {'id': todo.id});

      expect(gateway.scheduled, isEmpty);
    });
  });

  group('delete_todo', () {
    test('cancels the notifications of the linked reminders', () async {
      final todo = await service.createTodo(title: 'Groceries');
      final reminder = await service.createReminder(
        triggerAt: future,
        todoId: todo.id,
      );
      await notifications.handleReminderChanged(reminder.id);
      expect(gateway.scheduled, hasLength(1));

      await DeleteTodoTool(
        service,
        notifications,
      ).execute(const ToolContext(), {'id': todo.id});

      expect(gateway.scheduled, isEmpty);
    });
  });
}
