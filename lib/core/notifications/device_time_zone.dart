import 'package:flutter/foundation.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'reminder_notification_service.dart' show TimeZoneSignature;

/// Applies the device time zone to the `timezone` package.
///
/// The scheduling code converts wall-clock times through `tz.local`, which
/// defaults to UTC. This class detects the device's IANA zone once at startup
/// and again whenever the app resumes, and makes it the process-local zone.
///
/// Every failure is non-fatal and logged: when the zone cannot be read or is
/// unknown, [apply] returns null and the previous local zone stays in effect.
class DeviceTimeZone {
  DeviceTimeZone({
    Future<String?> Function()? readZoneName,
    DateTime Function()? clock,
  }) : _readZoneName = readZoneName ?? _platformZoneName,
       _clock = clock ?? DateTime.now;

  final Future<String?> Function() _readZoneName;
  final DateTime Function() _clock;

  /// Detects the device zone and makes it `tz.local`.
  ///
  /// Returns the signature of the applied zone, or null when the zone could
  /// not be read or is not in the IANA database.
  Future<TimeZoneSignature?> apply() async {
    try {
      final name = (await _readZoneName())?.trim();
      if (name == null || name.isEmpty) return null;
      if (!tz.timeZoneDatabase.isInitialized) {
        tzdata.initializeTimeZones();
      }
      tz.setLocalLocation(tz.getLocation(name));
      return currentSignature();
    } catch (error, stackTrace) {
      debugPrint('Time zone detection failed: $error\n$stackTrace');
      return null;
    }
  }

  /// The signature of the zone currently applied as `tz.local`.
  ///
  /// Services created after [apply] capture the applied zone; comparing this
  /// signature on resume detects a zone change even when the UTC offset is
  /// unchanged (for example Berlin to Paris).
  TimeZoneSignature currentSignature() {
    final now = _clock();
    final location = tz.local;
    return TimeZoneSignature(
      name: location.name,
      offsetMinutes: location
          .timeZone(now.millisecondsSinceEpoch)
          .offset
          .inMinutes,
    );
  }

  static Future<String?> _platformZoneName() async =>
      (await FlutterTimezone.getLocalTimezone()).identifier;
}
