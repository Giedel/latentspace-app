import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/notifications/flutter_local_notifications_gateway.dart';
import 'package:latentspace/core/notifications/notification_gateway.dart';

/// Gateway with the platform calls replaced, so alarm decisions are testable
/// without an Android device.
class _RecordingGateway extends FlutterLocalNotificationsGateway {
  _RecordingGateway() : super(platform: TargetPlatform.android);

  bool exactAvailable = true;
  bool grantExactAlarms = true;
  int exactAlarmRequests = 0;
  final List<bool> scheduledExact = [];
  final List<Object> scheduleErrors = [];

  @override
  Future<bool> canScheduleExactAlarms() async => exactAvailable;

  @override
  Future<bool> requestExactAlarmsPermission() async {
    exactAlarmRequests++;
    exactAvailable = grantExactAlarms;
    return grantExactAlarms;
  }

  @override
  Future<void> schedulePlatform(
    ReminderNotification notification, {
    required bool exact,
  }) async {
    scheduledExact.add(exact);
    if (scheduleErrors.isNotEmpty) {
      throw scheduleErrors.removeAt(0);
    }
  }

  @override
  Future<Set<int>> pendingIds() async => const {};
}

void main() {
  test('stays inert on a platform without notification support', () async {
    final gateway = FlutterLocalNotificationsGateway(
      platform: TargetPlatform.linux,
    );

    final capability = await gateway.initialize();

    expect(capability.supported, isFalse);
    await gateway.schedule(_notification());
    await gateway.cancel(1);
    await gateway.cancelAll({1, 2});
    expect(await gateway.pendingIds(), isEmpty);
    expect(await gateway.permissionsGranted(), isFalse);
    expect(await gateway.requestPermissions(), isFalse);
  });

  group('exact alarms', () {
    test('schedules exactly when the platform allows it', () async {
      final gateway = _RecordingGateway();

      await gateway.schedule(_notification());

      expect(gateway.scheduledExact, [true]);
      expect(gateway.exactAlarmRequests, 0);
    });

    test('reconcile never asks for the exact-alarm permission', () async {
      final gateway = _RecordingGateway()..exactAvailable = false;

      await gateway.reconcile([_notification()]);

      expect(gateway.exactAlarmRequests, 0);
      expect(gateway.scheduledExact, [false]);
    });

    test('an explicit schedule asks for the permission once', () async {
      final gateway = _RecordingGateway()..exactAvailable = false;

      await gateway.schedule(_notification(), requestExactAlarms: true);
      await gateway.schedule(_notification(), requestExactAlarms: true);

      expect(gateway.exactAlarmRequests, 1);
      expect(gateway.scheduledExact, [true, true]);
    });

    test('schedules inexactly when the permission is refused', () async {
      final gateway = _RecordingGateway()..exactAvailable = false;
      gateway.grantExactAlarms = false;

      await gateway.schedule(_notification(), requestExactAlarms: true);

      expect(gateway.scheduledExact, [false]);
    });

    test('asks again after the settings screen was dismissed', () async {
      final gateway = _RecordingGateway()..exactAvailable = false;
      gateway.grantExactAlarms = false;

      await gateway.schedule(_notification(), requestExactAlarms: true);
      await gateway.schedule(_notification(), requestExactAlarms: true);

      expect(gateway.exactAlarmRequests, 2);
      expect(gateway.scheduledExact, [false, false]);
    });

    test('falls back to inexact when the exact call fails', () async {
      final gateway = _RecordingGateway();
      gateway.scheduleErrors.add(
        PlatformException(code: 'exact_alarms_not_permitted'),
      );

      await gateway.schedule(_notification());

      expect(gateway.scheduledExact, [true, false]);
    });

    test('rethrows other scheduling errors', () async {
      final gateway = _RecordingGateway();
      gateway.scheduleErrors.add(StateError('channel down'));

      await expectLater(gateway.schedule(_notification()), throwsStateError);

      expect(gateway.scheduledExact, [true]);
    });
  });
}

ReminderNotification _notification() => ReminderNotification(
  id: 1,
  reminderId: 'reminder-1',
  title: 'Call mom',
  triggerAt: DateTime.utc(2026, 1, 2, 9),
);
