import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/notifications/notification_ids.dart';

void main() {
  group('stableNotificationId', () {
    test('is deterministic for the same occurrence key', () {
      expect(stableNotificationId('a'), stableNotificationId('a'));
      expect(stableNotificationId('a'), 1678518572);
    });

    test('differs between occurrence keys', () {
      expect(stableNotificationId('a'), isNot(stableNotificationId('b')));
      expect(stableNotificationId('b'), 1728851429);
    });

    test('stays in the positive 31-bit range Android accepts', () {
      for (final key in ['', 'a', 'reminder:1', 'x' * 500]) {
        final id = stableNotificationId(key);
        expect(id, greaterThan(0));
        expect(id, lessThanOrEqualTo(0x7fffffff));
      }
    });

    test('keeps a documented value for a reminder occurrence key', () {
      expect(
        stableNotificationId('reminder:11111111-1111-4111-8111-111111111111'),
        1303884557,
      );
    });
  });
}
