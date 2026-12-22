import 'package:timezone/timezone.dart' as tz;

/// Local wall-clock helpers bound to a single IANA time zone.
///
/// All conversions go through the injected [zone] (defaults to the machine
/// zone), so scheduling behavior is testable and independent of the host.
/// Wall-clock arithmetic keeps the clock time and lets the zone decide the
/// UTC offset, which is what makes it correct across DST transitions.
class SchedulingTime {
  /// Creates helpers bound to [zone], or the machine zone when omitted.
  SchedulingTime({tz.Location? zone})
    : _zone = zone; // ignore: prefer_initializing_formals

  final tz.Location? _zone;

  /// The IANA zone all conversions use.
  ///
  /// Without an injected zone this reads `tz.local` on every access, so a
  /// time-zone change during the session is honored by later conversions.
  tz.Location get zone => _zone ?? tz.local;

  /// Converts [value] to the same instant in UTC.
  DateTime toUtc(DateTime value) => value.toUtc();

  /// Converts [instant] to the same instant in [zone].
  DateTime toLocal(DateTime instant) => tz.TZDateTime.from(instant, zone);

  /// The first instant of the local calendar day that contains [instant].
  DateTime startOfLocalDay(DateTime instant) {
    final local = toLocal(instant);
    return localDate(local.year, local.month, local.day, 0, 0);
  }

  /// The instant whose wall clock in [zone] reads the given fields.
  ///
  /// Out-of-range fields are normalized by the zone implementation, so
  /// `localDate(2026, 1, 32, 9, 0)` is February 1 at 09:00. [second] and
  /// [millisecond] default to zero for callers that only need minute precision.
  DateTime localDate(
    int year,
    int month,
    int day,
    int hour,
    int minute, [
    int second = 0,
    int millisecond = 0,
  ]) =>
      tz.TZDateTime(zone, year, month, day, hour, minute, second, millisecond);

  /// [local]'s wall clock moved by [days] calendar days in [zone].
  ///
  /// The clock time is preserved even when the day is 23 or 25 hours long
  /// because of a DST transition.
  DateTime addLocalDays(DateTime local, int days) {
    final inZone = toLocal(local);
    return localDate(
      inZone.year,
      inZone.month,
      inZone.day + days,
      inZone.hour,
      inZone.minute,
      inZone.second,
      inZone.millisecond,
    );
  }

  /// [local]'s wall clock moved by [months] calendar months in [zone].
  ///
  /// Returns null when the target month has no such day (for example
  /// January 31 plus one month), so callers never get a silently normalized
  /// date.
  DateTime? addLocalMonths(DateTime local, int months) {
    final inZone = toLocal(local);
    final monthIndex = inZone.month - 1 + months;
    final year = inZone.year + (monthIndex - monthIndex % 12) ~/ 12;
    final month = monthIndex % 12 + 1;
    final result = localDate(
      year,
      month,
      inZone.day,
      inZone.hour,
      inZone.minute,
      inZone.second,
      inZone.millisecond,
    );
    if (result.month != month) return null;
    return result;
  }
}
