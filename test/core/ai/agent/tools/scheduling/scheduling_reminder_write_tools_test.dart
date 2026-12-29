import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/create_reminder_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/delete_reminder_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/update_reminder_tool.dart';
import 'package:latentspace/core/ai/agent/tools/tool_cancellation.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/notifications/reminder_notification_service.dart';
import 'package:latentspace/core/scheduling/scheduling_service.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import '../../../../../helpers/test_database.dart';
import 'notification_test_support.dart';

void main() {
  late AppDatabase database;
  late SchedulingService service;
  late ReminderNotificationService notifications;
  late DateTime now;

  /// A reminder time that is still to come.
  final trigger = DateTime.utc(2026, 1, 1, 18);

  setUpAll(() {
    tzdata.initializeTimeZones();
  });

  setUp(() {
    database = createTestDatabase();
    now = DateTime.utc(2026, 1, 1, 12);
    service = SchedulingService(
      events: database.scheduleEventDao,
      reminders: database.reminderDao,
      todos: database.todoItemDao,
      clock: () => now,
    );
    notifications = createTestNotificationService(database, clock: () => now);
  });

  tearDown(() async {
    await database.close();
  });

  group('create_reminder', () {
    test('creates a standalone reminder with a title', () async {
      final result = await CreateReminderTool(service, notifications).execute(
        const ToolContext(),
        {'title': '  Call mom  ', 'trigger_at': trigger.toIso8601String()},
      );
      final output = result.toJson();

      expect(output['id'], isA<String>());
      expect(output['title'], 'Call mom');
      expect(output['created'], isTrue);
      final stored = await service.getReminder(output['id']! as String);
      expect(stored, isNotNull);
      expect(stored!.title, 'Call mom');
      expect(stored.triggerAt, trigger);
    });

    test('creates a reminder linked to a todo', () async {
      final todo = await service.createTodo(title: 'Parent');

      final result = await CreateReminderTool(service, notifications).execute(
        const ToolContext(),
        {'trigger_at': trigger.toIso8601String(), 'todo_id': todo.id},
      );

      final stored = await service.getReminder(
        result.toJson()['id']! as String,
      );
      expect(stored!.todoId, todo.id);
      expect(stored.eventId, isNull);
    });

    test('rejects a reminder without a title or parent', () async {
      await expectLater(
        CreateReminderTool(service, notifications).execute(
          const ToolContext(),
          {'trigger_at': trigger.toIso8601String()},
        ),
        throwsA(isA<ToolValidationException>()),
      );
      expect(await database.reminderDao.getPendingReminders(), isEmpty);
    });

    test('rejects two parents at once', () async {
      final todo = await service.createTodo(title: 'Parent');
      final event = await service.createEvent(
        title: 'Parent',
        startAt: now,
        endAt: now.add(const Duration(hours: 1)),
      );

      await expectLater(
        CreateReminderTool(service, notifications).execute(
          const ToolContext(),
          {
            'trigger_at': trigger.toIso8601String(),
            'event_id': event.id,
            'todo_id': todo.id,
          },
        ),
        throwsA(isA<ToolValidationException>()),
      );
    });

    test('rejects a missing parent', () async {
      await expectLater(
        CreateReminderTool(service, notifications).execute(
          const ToolContext(),
          {'trigger_at': trigger.toIso8601String(), 'todo_id': 'missing'},
        ),
        throwsA(isA<ToolValidationException>()),
      );
    });

    test('does not write after cancellation', () async {
      final token = ToolCancellation()..cancel();

      await expectLater(
        CreateReminderTool(service, notifications).execute(
          ToolContext(cancellation: token),
          {'title': 'Cancelled', 'trigger_at': trigger.toIso8601String()},
        ),
        throwsA(isA<ToolCancelledException>()),
      );
      expect(await database.reminderDao.getPendingReminders(), isEmpty);
    });
  });

  group('update_reminder', () {
    late Reminder reminder;

    setUp(() async {
      reminder = await service.createReminder(title: 'Old', triggerAt: trigger);
    });

    test('updates the title and trigger instant', () async {
      final later = now.add(const Duration(hours: 2));

      final result = await UpdateReminderTool(service, notifications).execute(
        const ToolContext(),
        {
          'id': reminder.id,
          'title': 'New',
          'trigger_at': later.toIso8601String(),
        },
      );

      expect(result.toJson()['title'], 'New');
      expect(result.toJson()['updated'], isTrue);
      final stored = await service.getReminder(reminder.id);
      expect(stored!.title, 'New');
      expect(stored.triggerAt, later);
    });

    test('rejects an update with no fields', () async {
      await expectLater(
        UpdateReminderTool(
          service,
          notifications,
        ).execute(const ToolContext(), {'id': reminder.id}),
        throwsA(isA<ToolValidationException>()),
      );
    });

    test('rejects a missing reminder', () async {
      await expectLater(
        UpdateReminderTool(
          service,
          notifications,
        ).execute(const ToolContext(), {'id': 'missing', 'title': 'x'}),
        throwsA(isA<ToolExecutionException>()),
      );
    });
  });

  group('delete_reminder', () {
    test('soft-deletes the reminder', () async {
      final reminder = await service.createReminder(
        title: 'Temp',
        triggerAt: trigger,
      );

      final result = await DeleteReminderTool(
        service,
        notifications,
      ).execute(const ToolContext(), {'id': reminder.id});

      expect(result.toJson(), containsPair('id', reminder.id));
      expect(result.toJson()['deleted'], isTrue);
      expect(await service.getReminder(reminder.id), isNull);
      expect(await database.reminderDao.findById(reminder.id), isNotNull);
    });

    test('rejects a missing reminder', () async {
      await expectLater(
        DeleteReminderTool(
          service,
          notifications,
        ).execute(const ToolContext(), {'id': 'missing'}),
        throwsA(isA<ToolExecutionException>()),
      );
    });

    test('does not delete after cancellation', () async {
      final reminder = await service.createReminder(
        title: 'Keep',
        triggerAt: trigger,
      );
      final token = ToolCancellation()..cancel();

      await expectLater(
        DeleteReminderTool(
          service,
          notifications,
        ).execute(ToolContext(cancellation: token), {'id': reminder.id}),
        throwsA(isA<ToolCancelledException>()),
      );
      expect(await service.getReminder(reminder.id), isNotNull);
    });
  });
}
