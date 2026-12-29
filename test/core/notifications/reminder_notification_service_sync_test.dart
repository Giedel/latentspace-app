import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/notifications/reminder_notification_service.dart';

import 'notification_service_test_context.dart';

void main() {
  setUp(setUpNotificationService);
  tearDown(() async {
    await database.close();
  });

  group('handleReminderChanged', () {
    test('schedules a created reminder with a stable id', () async {
      await notifications.initialize();
      final reminder = await scheduling.createReminder(
        title: 'Call mom',
        triggerAt: futureTrigger,
      );

      await notifications.handleReminderChanged(reminder.id);

      final sent = gateway.scheduled.values.single;
      expect(sent.reminderId, reminder.id);
      expect(sent.title, 'Call mom');
      expect(sent.triggerAt, futureTrigger);
      expect(
        sent.id,
        ReminderNotificationService.notificationIdFor(reminder.id),
      );
    });

    test('reschedules an updated reminder under the same id', () async {
      await notifications.initialize();
      final reminder = await scheduling.createReminder(
        title: 'Call mom',
        triggerAt: futureTrigger,
      );
      await notifications.handleReminderChanged(reminder.id);
      final firstId = gateway.scheduled.keys.single;

      final laterTrigger = futureTrigger.add(const Duration(hours: 2));
      await scheduling.updateReminder(
        reminder.id,
        title: 'Call dad',
        triggerAt: laterTrigger,
      );
      await notifications.handleReminderChanged(reminder.id);

      expect(gateway.scheduled.length, 1);
      final sent = gateway.scheduled.values.single;
      expect(sent.id, firstId);
      expect(sent.title, 'Call dad');
      expect(sent.triggerAt, laterTrigger);
    });

    test('does not request permission for a model-driven change', () async {
      gateway.permissionGranted = false;
      await notifications.initialize();
      final reminder = await scheduling.createReminder(
        title: 'Call mom',
        triggerAt: futureTrigger,
      );

      await notifications.handleReminderChanged(reminder.id);

      expect(gateway.permissionRequests, 0);
      expect(gateway.scheduled, isEmpty);
    });

    test('does not request exact alarms for a model-driven change', () async {
      await notifications.initialize();
      final reminder = await scheduling.createReminder(
        title: 'Call mom',
        triggerAt: futureTrigger,
      );

      await notifications.handleReminderChanged(reminder.id);

      expect(gateway.exactAlarmRequests, 0);
      expect(gateway.scheduled, hasLength(1));
    });

    test('a user-initiated change may request permission and exact '
        'alarms', () async {
      gateway.permissionGranted = false;
      gateway.grantOnRequest = true;
      await notifications.initialize();
      final reminder = await scheduling.createReminder(
        title: 'Call mom',
        triggerAt: futureTrigger,
      );

      await notifications.handleReminderChanged(
        reminder.id,
        userInitiated: true,
      );

      expect(gateway.permissionRequests, 1);
      expect(gateway.exactAlarmRequests, 1);
      expect(gateway.scheduled, hasLength(1));
    });

    test('cancels the notification of a deleted reminder', () async {
      await notifications.initialize();
      final reminder = await scheduling.createReminder(
        title: 'Call mom',
        triggerAt: futureTrigger,
      );
      await notifications.handleReminderChanged(reminder.id);
      expect(gateway.scheduled, isNotEmpty);

      await scheduling.deleteReminder(reminder.id);
      await notifications.handleReminderChanged(reminder.id);

      expect(gateway.scheduled, isEmpty);
      expect(gateway.cancelled, [
        ReminderNotificationService.notificationIdFor(reminder.id),
      ]);
    });

    test('cancels linked reminders when a todo completes', () async {
      await notifications.initialize();
      final todo = await scheduling.createTodo(title: 'Groceries');
      final reminder = await scheduling.createReminder(
        triggerAt: futureTrigger,
        todoId: todo.id,
      );
      await notifications.handleReminderChanged(reminder.id);
      expect(gateway.scheduled, isNotEmpty);

      await scheduling.completeTodo(todo.id);
      await notifications.handleReminderChanged(reminder.id);

      expect(gateway.scheduled, isEmpty);
    });

    test('does not notify for a reminder whose trigger has passed', () async {
      await notifications.initialize();
      final reminder = await createDueReminder(
        title: 'Missed',
        triggerAt: now.subtract(const Duration(minutes: 1)),
      );

      await notifications.handleReminderChanged(reminder.id);

      expect(gateway.scheduled, isEmpty);
    });

    test('does not notify for a delivered reminder', () async {
      await notifications.initialize();
      final reminder = await scheduling.createReminder(
        title: 'Done',
        triggerAt: futureTrigger,
      );
      await database.reminderDao.markDelivered(reminder.id, deliveredAt: now);

      await notifications.handleReminderChanged(reminder.id);

      expect(gateway.scheduled, isEmpty);
    });

    test('does not notify for a deleted reminder', () async {
      await notifications.initialize();
      final reminder = await scheduling.createReminder(
        title: 'Gone',
        triggerAt: futureTrigger,
      );
      await database.reminderDao.softDeleteReminder(
        reminder.id,
        deletedAt: now,
      );

      await notifications.handleReminderChanged(reminder.id);

      expect(gateway.scheduled, isEmpty);
    });

    test('uses the parent title when the reminder has none', () async {
      await notifications.initialize();
      final event = await scheduling.createEvent(
        title: 'Dentist',
        startAt: futureTrigger,
        endAt: futureTrigger.add(const Duration(hours: 1)),
      );
      final reminder = await scheduling.createReminder(
        triggerAt: futureTrigger,
        eventId: event.id,
      );

      await notifications.handleReminderChanged(reminder.id);

      expect(gateway.scheduled.values.single.title, 'Dentist');
    });

    test('skips a linked reminder whose parent is gone', () async {
      await notifications.initialize();
      final event = await scheduling.createEvent(
        title: 'Dentist',
        startAt: futureTrigger,
        endAt: futureTrigger.add(const Duration(hours: 1)),
      );
      final reminder = await scheduling.createReminder(
        triggerAt: futureTrigger,
        eventId: event.id,
      );
      await database.scheduleEventDao.softDeleteEvent(event.id, deletedAt: now);

      await notifications.handleReminderChanged(reminder.id);

      expect(gateway.scheduled, isEmpty);
    });
  });

  group('handleReminderChanged reports', () {
    Future<ReminderAlert> change({bool delete = false}) async {
      await notifications.initialize();
      final reminder = await scheduling.createReminder(
        title: 'Call mom',
        triggerAt: futureTrigger,
      );
      if (delete) await scheduling.deleteReminder(reminder.id);
      return notifications.handleReminderChanged(reminder.id);
    }

    test('a scheduled alert', () async {
      expect(await change(), ReminderAlert.scheduled);
    });

    test('an alert blocked by the missing permission', () async {
      gateway.permissionGranted = false;
      expect(await change(), ReminderAlert.blocked);
    });

    test('no alert for a deleted reminder', () async {
      expect(await change(delete: true), ReminderAlert.notNeeded);
    });
  });
}
