import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/notifications/notification_gateway.dart';
import 'package:latentspace/core/notifications/reminder_notification_service.dart';

import 'notification_service_test_context.dart';

void main() {
  setUp(setUpNotificationService);
  tearDown(() async {
    await database.close();
  });

  group('reconcile', () {
    test('schedules every upcoming reminder and cancels stale ids', () async {
      await notifications.initialize();
      final first = await scheduling.createReminder(
        title: 'First',
        triggerAt: futureTrigger,
      );
      final second = await scheduling.createReminder(
        title: 'Second',
        triggerAt: futureTrigger.add(const Duration(hours: 1)),
      );
      await gateway.schedule(
        ReminderNotification(
          id: 99,
          reminderId: 'gone',
          title: 'Gone',
          triggerAt: futureTrigger,
        ),
      );

      await notifications.reconcile();

      expect(
        gateway.scheduled.keys,
        unorderedEquals([
          ReminderNotificationService.notificationIdFor(first.id),
          ReminderNotificationService.notificationIdFor(second.id),
        ]),
      );
      expect(gateway.cancelled, [99]);
    });

    test('is idempotent', () async {
      await notifications.initialize();
      await scheduling.createReminder(title: 'First', triggerAt: futureTrigger);

      await notifications.reconcile();
      await notifications.reconcile();

      expect(gateway.scheduled.length, 1);
    });

    test('keeps only the nearest reminders up to the limit', () async {
      final bounded = ReminderNotificationService(
        gateway: gateway,
        reminders: database.reminderDao,
        events: database.scheduleEventDao,
        todos: database.todoItemDao,
        clock: () => now,
        timeZoneSignature: () =>
            TimeZoneSignature(name: zoneName, offsetMinutes: 0),
        maxScheduled: 2,
      );
      await bounded.initialize();
      for (var hour = 1; hour <= 4; hour++) {
        await scheduling.createReminder(
          title: 'Reminder $hour',
          triggerAt: futureTrigger.add(Duration(hours: hour)),
        );
      }

      await bounded.reconcile();

      expect(gateway.scheduled.values.map((n) => n.title), [
        'Reminder 1',
        'Reminder 2',
      ]);
    });

    test('does nothing when the platform is unsupported', () async {
      gateway.capability = NotificationCapability.unsupported;
      await notifications.initialize();

      await notifications.reconcile();

      expect(gateway.calls, ['initialize']);
    });
  });

  group('permissions', () {
    test('reconcile never prompts the user', () async {
      gateway.permissionGranted = false;
      await notifications.initialize();
      await scheduling.createReminder(title: 'First', triggerAt: futureTrigger);

      await notifications.reconcile();

      expect(gateway.permissionRequests, 0);
      expect(gateway.scheduled, isEmpty);
    });

    test(
      'a reminder change asks once when it has something to schedule',
      () async {
        gateway.permissionGranted = false;
        await notifications.initialize();
        final reminder = await scheduling.createReminder(
          title: 'First',
          triggerAt: futureTrigger,
        );

        await notifications.handleReminderChanged(reminder.id);

        expect(gateway.permissionRequests, 1);
        expect(gateway.scheduled, hasLength(1));
      },
    );

    test(
      'a reminder change does not ask when there is nothing to schedule',
      () async {
        gateway.permissionGranted = false;
        await notifications.initialize();
        final reminder = await scheduling.createReminder(
          title: 'Missed',
          triggerAt: now.subtract(const Duration(minutes: 1)),
        );

        await notifications.handleReminderChanged(reminder.id);

        expect(gateway.permissionRequests, 0);
      },
    );

    test('ensurePermissions forwards an explicit request', () async {
      gateway.permissionGranted = false;
      await notifications.initialize();

      final granted = await notifications.ensurePermissions();

      expect(granted, isTrue);
      expect(gateway.permissionRequests, 1);
    });
  });
}
