import 'dart:async';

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

    test('keeps the pending alarm of a due reminder', () async {
      await notifications.initialize();
      final due = await scheduling.createReminder(
        title: 'Due',
        triggerAt: now.subtract(const Duration(minutes: 5)),
      );
      final id = ReminderNotificationService.notificationIdFor(due.id);
      await gateway.schedule(
        ReminderNotification(
          id: id,
          reminderId: due.id,
          title: 'Due',
          triggerAt: due.triggerAt,
        ),
      );
      // The sweep spares a due reminder whose alarm is still pending, so the
      // reconcile that follows must not cancel that alarm either.
      expect(await notifications.sweepDelivered(), 0);

      await notifications.reconcile();

      expect(gateway.scheduled.keys, contains(id));
      expect(gateway.cancelled, isNot(contains(id)));
      expect(
        (await database.reminderDao.findById(due.id))?.deliveredAt,
        isNull,
      );
    });

    test('does nothing when the platform is unsupported', () async {
      gateway.capability = NotificationCapability.unsupported;
      await notifications.initialize();

      await notifications.reconcile();

      expect(gateway.calls, ['initialize']);
    });

    test('keeps looking past a first window of invalid entries', () async {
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
      // Five reminders trigger exactly now, so they are not schedulable and
      // fill the first window; the two valid ones come after them.
      for (var minute = 0; minute < 5; minute++) {
        await scheduling.createReminder(
          title: 'Expired $minute',
          triggerAt: now,
        );
      }
      await scheduling.createReminder(
        title: 'Valid first',
        triggerAt: futureTrigger,
      );
      await scheduling.createReminder(
        title: 'Valid second',
        triggerAt: futureTrigger.add(const Duration(hours: 1)),
      );

      await bounded.reconcile();

      expect(gateway.scheduled.values.map((n) => n.title), [
        'Valid first',
        'Valid second',
      ]);
    });

    test('a queued change is applied after an in-flight reconcile', () async {
      await notifications.initialize();
      final reminder = await scheduling.createReminder(
        title: 'Call mom',
        triggerAt: futureTrigger,
      );
      final gate = Completer<void>();
      gateway.scheduleGate = gate.future;
      gateway.scheduleEntered = Completer<void>();

      final reconcile = notifications.reconcile();
      await gateway.scheduleEntered!.future;
      // The reminder is deleted while the reconcile is still scheduling.
      await scheduling.deleteReminder(reminder.id);
      final change = notifications.handleReminderChanged(reminder.id);
      // Let every runnable continuation run: without serialization the change
      // would cancel now and the reconcile would then re-schedule the stale
      // trigger; with serialization the change waits for the reconcile.
      await pumpEventQueue();
      gate.complete();
      await reconcile;
      await change;

      expect(gateway.scheduled, isEmpty);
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

    test('reconcile cancels stale notifications without permission', () async {
      gateway.permissionGranted = false;
      await notifications.initialize();
      final reminder = await scheduling.createReminder(
        title: 'Gone',
        triggerAt: futureTrigger,
      );
      await scheduling.deleteReminder(reminder.id);
      final staleId = ReminderNotificationService.notificationIdFor(
        reminder.id,
      );
      await gateway.schedule(
        ReminderNotification(
          id: staleId,
          reminderId: reminder.id,
          title: 'Gone',
          triggerAt: futureTrigger,
        ),
      );

      await notifications.reconcile();

      expect(gateway.scheduled, isEmpty);
      expect(gateway.cancelled, contains(staleId));
      expect(gateway.permissionRequests, 0);
    });

    test(
      'a user-initiated change asks once when there is something to '
      'schedule',
      () async {
        gateway.permissionGranted = false;
        await notifications.initialize();
        final reminder = await scheduling.createReminder(
          title: 'First',
          triggerAt: futureTrigger,
        );

        await notifications.handleReminderChanged(
          reminder.id,
          userInitiated: true,
        );

        expect(gateway.permissionRequests, 1);
        expect(gateway.scheduled, hasLength(1));
      },
    );

    test(
      'a user-initiated change does not ask when there is nothing to '
      'schedule',
      () async {
        gateway.permissionGranted = false;
        await notifications.initialize();
        final reminder = await scheduling.createReminder(
          title: 'Missed',
          triggerAt: now.subtract(const Duration(minutes: 1)),
        );

        await notifications.handleReminderChanged(
          reminder.id,
          userInitiated: true,
        );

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
