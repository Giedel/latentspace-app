import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/notifications/device_time_zone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

void main() {
  setUpAll(tzdata.initializeTimeZones);
  tearDown(() => tz.setLocalLocation(tz.getLocation('Etc/UTC')));

  group('DeviceTimeZone.apply', () {
    test('makes the device zone the process-local zone', () async {
      final device = DeviceTimeZone(readZoneName: () async => 'Europe/Berlin');

      final signature = await device.apply();

      expect(tz.local.name, 'Europe/Berlin');
      expect(signature?.name, 'Europe/Berlin');
    });

    test('keeps the previous zone when detection throws', () async {
      tz.setLocalLocation(tz.getLocation('Europe/Berlin'));
      final device = DeviceTimeZone(
        readZoneName: () async => throw Exception('no platform channel'),
      );

      final signature = await device.apply();

      expect(signature, isNull);
      expect(tz.local.name, 'Europe/Berlin');
    });

    test('reports a detection failure without failing', () async {
      final messages = <String>[];
      final original = debugPrint;
      debugPrint = (message, {wrapWidth}) {
        if (message != null) messages.add(message);
      };
      addTearDown(() => debugPrint = original);
      final device = DeviceTimeZone(
        readZoneName: () async => throw Exception('no platform channel'),
      );

      expect(await device.apply(), isNull);
      expect(messages.single, contains('no platform channel'));
    });

    test('ignores an unknown zone name', () async {
      final device = DeviceTimeZone(readZoneName: () async => 'Not/AZone');

      expect(await device.apply(), isNull);
      expect(tz.local.name, 'Etc/UTC');
    });

    test('ignores an empty zone name', () async {
      final device = DeviceTimeZone(readZoneName: () async => '  ');

      expect(await device.apply(), isNull);
      expect(tz.local.name, 'Etc/UTC');
    });

    test('current signature follows the applied zone', () async {
      final device = DeviceTimeZone(
        readZoneName: () async => 'Europe/Berlin',
        clock: () => DateTime.utc(2026, 7, 15, 12),
      );
      await device.apply();

      final signature = device.currentSignature();

      expect(signature.name, 'Europe/Berlin');
      // Europe/Berlin is UTC+2 in July.
      expect(signature.offsetMinutes, 120);
    });

    test('reports the offset of the applied zone', () async {
      final device = DeviceTimeZone(
        readZoneName: () async => 'Europe/Berlin',
        clock: () => DateTime.utc(2026, 1, 15, 12),
      );

      final signature = await device.apply();

      // Europe/Berlin is UTC+1 in January.
      expect(signature?.offsetMinutes, 60);
    });
  });
}
