import 'package:flutter_test/flutter_test.dart';

import 'notification_service_test_context.dart';

void main() {
  setUp(setUpNotificationService);
  tearDown(() async {
    await database.close();
  });

  group('onAppResumed', () {
    test('reconciles after a time-zone change', () async {
      await notifications.initialize();
      await scheduling.createReminder(title: 'First', triggerAt: futureTrigger);
      expect(gateway.scheduled, isEmpty);

      zoneName = 'Europe/Berlin';
      await notifications.onAppResumed();

      expect(gateway.scheduled, hasLength(1));
    });

    test('does nothing when the time zone is unchanged', () async {
      await notifications.initialize();
      final callsAfterInitialize = List.of(gateway.calls);

      await notifications.onAppResumed();

      expect(gateway.calls, callsAfterInitialize);
    });

    test('does nothing before initialization', () async {
      await notifications.onAppResumed();

      expect(gateway.calls, isEmpty);
    });

    test('reconciles after notification permission is granted', () async {
      gateway.permissionGranted = false;
      await notifications.initialize();
      await scheduling.createReminder(title: 'First', triggerAt: futureTrigger);
      await notifications.reconcile();
      expect(gateway.scheduled, isEmpty);

      gateway.permissionGranted = true;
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
  });
}
