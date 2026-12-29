import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/notifications/notification_gateway.dart';
import 'package:latentspace/core/notifications/reminder_notification_service.dart';
import 'package:latentspace/core/scheduling/upcoming_agenda.dart';

import 'notification_service_test_context.dart';

void main() {
  setUp(setUpNotificationService);
  tearDown(() async {
    await database.close();
  });

  group('sweepDelivered', () {
    test('retires due reminders and keeps future ones pending', () async {
      await notifications.initialize();
      final due = await createDueReminder(
        title: 'Due',
        triggerAt: now.subtract(const Duration(minutes: 5)),
      );
      final future = await scheduling.createReminder(
        title: 'Future',
        triggerAt: futureTrigger,
      );

      final count = await notifications.sweepDelivered();

      expect(count, 1);
      expect((await database.reminderDao.findById(due.id))?.deliveredAt, now);
      expect(
        (await database.reminderDao.findById(future.id))?.deliveredAt,
        isNull,
      );
      final pending = await database.reminderDao.getPendingReminders();
      expect(pending.map((r) => r.id), [future.id]);
    });

    test('is idempotent', () async {
      await notifications.initialize();
      await createDueReminder(
        title: 'Due',
        triggerAt: now.subtract(const Duration(minutes: 5)),
      );

      expect(await notifications.sweepDelivered(), 1);
      expect(await notifications.sweepDelivered(), 0);
    });

    test('keeps a due reminder whose alarm is still pending', () async {
      await notifications.initialize();
      final due = await createDueReminder(
        title: 'Due',
        triggerAt: now.subtract(const Duration(minutes: 5)),
      );
      await gateway.schedule(
        ReminderNotification(
          id: ReminderNotificationService.notificationIdFor(due.id),
          reminderId: due.id,
          title: 'Due',
          triggerAt: due.triggerAt,
        ),
      );

      final count = await notifications.sweepDelivered();

      expect(count, 0);
      expect(
        (await database.reminderDao.findById(due.id))?.deliveredAt,
        isNull,
      );
    });

    test('keeps due reminders when permission is not granted', () async {
      gateway.permissionGranted = false;
      await notifications.initialize();
      final due = await createDueReminder(
        title: 'Due',
        triggerAt: now.subtract(const Duration(minutes: 5)),
      );

      expect(await notifications.sweepDelivered(), 0);
      expect(
        (await database.reminderDao.findById(due.id))?.deliveredAt,
        isNull,
      );
      expect(
        (await database.reminderDao.getPendingReminders()).map((r) => r.id),
        [due.id],
      );
    });

    test('retires due reminders on a platform without notifications', () async {
      gateway.capability = NotificationCapability.unsupported;
      await notifications.initialize();
      final due = await createDueReminder(
        title: 'Due',
        triggerAt: now.subtract(const Duration(minutes: 5)),
      );

      expect(await notifications.sweepDelivered(), 1);
      expect((await database.reminderDao.findById(due.id))?.deliveredAt, now);
    });
  });

  group('a reminder that is due', () {
    Future<List<UpcomingItem>> missed() async {
      await notifications.settleDelivered();
      return scheduling.getMissedReminders();
    }

    Future<void> createDue() => createDueReminder(
      title: 'Call mom',
      triggerAt: now.subtract(const Duration(minutes: 5)),
    );

    test('is missed when notifications were not allowed', () async {
      gateway.permissionGranted = false;
      await notifications.initialize();
      await createDue();

      expect((await missed()).single.title, 'Call mom');
    });

    test('is not missed when it could alert', () async {
      await notifications.initialize();
      await createDue();

      expect(await missed(), isEmpty);
    });

    test('stays listed until the platform is ready', () async {
      await createDue();

      expect(await missed(), hasLength(1));
    });

    test('is not listed once deleted, or when its parent is', () async {
      gateway.permissionGranted = false;
      await notifications.initialize();
      await createDue();
      await scheduling.deleteReminder((await missed()).single.sourceId);
      final todo = await scheduling.createTodo(title: 'Pay rent');
      await scheduling.createReminder(
        triggerAt: futureTrigger,
        todoId: todo.id,
      );
      now = futureTrigger.add(const Duration(minutes: 1));
      final linked = (await missed()).single;
      expect(linked.title, 'Pay rent');

      // Only the parent row goes, as after a partial restore.
      await database.todoItemDao.softDeleteTodo(todo.id, deletedAt: now);
      expect(await missed(), isEmpty);
    });
  });
}
