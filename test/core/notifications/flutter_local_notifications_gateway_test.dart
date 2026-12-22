import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/notifications/flutter_local_notifications_gateway.dart';
import 'package:latentspace/core/notifications/notification_gateway.dart';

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
}

ReminderNotification _notification() => ReminderNotification(
  id: 1,
  reminderId: 'reminder-1',
  title: 'Call mom',
  triggerAt: DateTime.utc(2026, 1, 2, 9),
);
