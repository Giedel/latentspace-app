import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/notifications/reminder_notification_service.dart';

import 'notification_service_test_context.dart';

void main() {
  setUp(setUpNotificationService);
  tearDown(() async {
    await database.close();
  });

  ReminderNotificationService withZoneRefresh({
    required Future<void> Function() refreshTimeZone,
    Duration timeZoneRefreshTimeout = const Duration(seconds: 2),
  }) => ReminderNotificationService(
    gateway: gateway,
    reminders: database.reminderDao,
    events: database.scheduleEventDao,
    todos: database.todoItemDao,
    clock: () => now,
    timeZoneSignature: () =>
        TimeZoneSignature(name: zoneName, offsetMinutes: 0),
    refreshTimeZone: refreshTimeZone,
    timeZoneRefreshTimeout: timeZoneRefreshTimeout,
  );

  group('onAppResumed', () {
    test('reconciles after a time-zone change', () async {
      await notifications.initialize();
      await scheduling.createReminder(title: 'First', triggerAt: futureTrigger);
      expect(gateway.scheduled, isEmpty);

      zoneName = 'Europe/Berlin';
      await notifications.onAppResumed();

      expect(gateway.scheduled, hasLength(1));
    });

    test('only probes the permission when nothing changed', () async {
      await notifications.initialize();
      final callsAfterInitialize = List.of(gateway.calls);

      await notifications.onAppResumed();

      expect(gateway.calls.skip(callsAfterInitialize.length), [
        'permissionsGranted',
      ]);
    });

    test('refreshes the time zone before comparing the signature', () async {
      final service = withZoneRefresh(
        refreshTimeZone: () async => zoneName = 'Europe/Berlin',
      );
      await service.initialize();
      await scheduling.createReminder(title: 'First', triggerAt: futureTrigger);

      await service.onAppResumed();

      expect(gateway.scheduled, hasLength(1));
    });

    test(
      'refreshes the time zone only after the previous work finished',
      () async {
        final order = <String>[];
        final service = withZoneRefresh(
          refreshTimeZone: () async => order.add('refresh'),
        );
        await service.initialize();
        await scheduling.createReminder(
          title: 'First',
          triggerAt: futureTrigger,
        );
        final gate = Completer<void>();
        gateway.scheduleGate = gate.future;
        gateway.scheduleEntered = Completer<void>();

        final reconcile = service.reconcile();
        await gateway.scheduleEntered!.future;
        final resumed = service.onAppResumed();
        await pumpEventQueue();
        expect(order, isEmpty);

        gate.complete();
        await reconcile;
        await resumed;

        expect(order, ['refresh']);
      },
    );

    test('a stuck time-zone refresh does not block the queue', () async {
      final never = Completer<void>();
      final service = withZoneRefresh(
        refreshTimeZone: () => never.future,
        timeZoneRefreshTimeout: const Duration(milliseconds: 10),
      );
      await service.initialize();
      final callsAfterInitialize = List.of(gateway.calls);

      await service.onAppResumed().timeout(const Duration(seconds: 5));

      expect(gateway.calls.skip(callsAfterInitialize.length), [
        'permissionsGranted',
      ]);
    });

    test(
      'reconciles after the permission changed following a failed reconcile',
      () async {
        gateway.permissionGranted = false;
        await notifications.initialize();
        gateway.pendingIdsError = StateError('platform unavailable');
        await expectLater(
          notifications.reconcile(),
          throwsA(isA<StateError>()),
        );

        gateway.permissionGranted = true;
        await scheduling.createReminder(
          title: 'First',
          triggerAt: futureTrigger,
        );
        await notifications.onAppResumed();

        expect(gateway.scheduled, hasLength(1));
      },
    );

    test('probes the permission after a cancel-only change', () async {
      gateway.permissionGranted = false;
      await notifications.initialize();
      final reminder = await scheduling.createReminder(
        title: 'First',
        triggerAt: futureTrigger,
      );
      await scheduling.deleteReminder(reminder.id);
      await notifications.handleReminderChanged(reminder.id);
      gateway.permissionGranted = true;
      await scheduling.createReminder(
        title: 'Second',
        triggerAt: futureTrigger,
      );

      await notifications.onAppResumed();

      expect(gateway.scheduled, hasLength(1));
    });

    test('keeps the old signature when the reconcile fails', () async {
      await notifications.initialize();
      await scheduling.createReminder(title: 'First', triggerAt: futureTrigger);
      zoneName = 'Europe/Berlin';
      gateway.scheduleError = StateError('platform unavailable');

      await expectLater(
        notifications.onAppResumed(),
        throwsA(isA<StateError>()),
      );
      // The failed reconcile must not have recorded the new zone, so the
      // next resume retries it.
      await notifications.onAppResumed();

      expect(gateway.scheduled, hasLength(1));
    });

    test('retries a failed startup initialization on resume', () async {
      gateway.initializeError = StateError('channel unavailable');
      await expectLater(notifications.initialize(), throwsA(isA<StateError>()));
      await scheduling.createReminder(title: 'First', triggerAt: futureTrigger);

      await notifications.onAppResumed();

      expect(gateway.scheduled, hasLength(1));
    });
  });
}
