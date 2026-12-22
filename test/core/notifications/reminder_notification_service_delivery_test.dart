import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/notifications/notification_gateway.dart';
import 'package:latentspace/core/notifications/reminder_notification_service.dart';

import 'notification_service_test_context.dart';

void main() {
  setUp(setUpNotificationService);
  tearDown(() async {
    await database.close();
  });

  group('sweepDelivered', () {
    test('retires due reminders and keeps future ones pending', () async {
      await notifications.initialize();
      final due = await scheduling.createReminder(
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
      await scheduling.createReminder(
        title: 'Due',
        triggerAt: now.subtract(const Duration(minutes: 5)),
      );

      expect(await notifications.sweepDelivered(), 1);
      expect(await notifications.sweepDelivered(), 0);
    });

    test('keeps a due reminder whose alarm is still pending', () async {
      await notifications.initialize();
      final due = await scheduling.createReminder(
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
      final due = await scheduling.createReminder(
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
      final due = await scheduling.createReminder(
        title: 'Due',
        triggerAt: now.subtract(const Duration(minutes: 5)),
      );

      expect(await notifications.sweepDelivered(), 1);
      expect((await database.reminderDao.findById(due.id))?.deliveredAt, now);
    });
  });
}
