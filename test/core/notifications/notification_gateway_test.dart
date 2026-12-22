import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/notifications/notification_gateway.dart';

import 'fake_notification_gateway.dart';

void main() {
  group('NotificationGateway.reconcile', () {
    test('schedules desired notifications and cancels stale ids', () async {
      final gateway = FakeNotificationGateway();
      await gateway.schedule(_notification(1, 'keep'));
      await gateway.schedule(_notification(2, 'stale'));

      await gateway.reconcile([
        _notification(1, 'keep'),
        _notification(3, 'new'),
      ]);

      expect(gateway.scheduled.keys, unorderedEquals([1, 3]));
      expect(gateway.cancelled, contains(2));
    });

    test('is idempotent: repeating it never duplicates an id', () async {
      final gateway = FakeNotificationGateway();
      final desired = [_notification(1, 'a'), _notification(2, 'b')];

      await gateway.reconcile(desired);
      await gateway.reconcile(desired);

      expect(gateway.scheduled.length, 2);
    });

    test('keeps the latest payload for a stable id', () async {
      final gateway = FakeNotificationGateway();

      await gateway.reconcile([_notification(1, 'old title')]);
      await gateway.reconcile([_notification(1, 'new title')]);

      expect(gateway.scheduled[1]?.title, 'new title');
      expect(gateway.scheduled.length, 1);
    });
  });
}

ReminderNotification _notification(int id, String title) =>
    ReminderNotification(
      id: id,
      reminderId: 'reminder-$id',
      title: title,
      triggerAt: DateTime.utc(2026, 1, 2, 9),
    );
