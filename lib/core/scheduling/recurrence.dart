import 'scheduling_errors.dart';
import 'scheduling_time.dart';

/// How often a [RecurrenceRule] repeats.
enum RecurrenceFrequency {
  /// Every [RecurrenceRule.interval] days.
  daily,

  /// Every [RecurrenceRule.interval] weeks, optionally limited to
  /// [RecurrenceRule.byWeekday].
  weekly,

  /// Every [RecurrenceRule.interval] months on the series start day.
  monthly,
}

/// A parsed subset of an iCalendar RRULE.
///
/// Supported parts are `FREQ` (required), `INTERVAL`, `COUNT`, `UNTIL` (UTC
/// only) and `BYDAY` (weekly only). Anything else is rejected with a
/// [SchedulingValidationException] instead of being approximated.
class RecurrenceRule {
  RecurrenceRule._({
    required this.frequency,
    required this.interval,
    required this.count,
    required this.untilUtc,
    required this.byWeekday,
  });

  /// Parses [rrule], for example `FREQ=WEEKLY;BYDAY=MO,WE,FR`.
  ///
  /// Keys and values are case-insensitive and may appear in any order.
  /// Throws [SchedulingValidationException] for empty, malformed or
  /// unsupported rules.
  factory RecurrenceRule.parse(String rrule) {
    final trimmed = rrule.trim();
    if (trimmed.isEmpty) {
      throw const SchedulingValidationException('Recurrence rule is empty');
    }

    final seen = <String>{};
    RecurrenceFrequency? frequency;
    var interval = 1;
    int? count;
    DateTime? untilUtc;
    Set<int>? byWeekday;

    for (final part in trimmed.split(';')) {
      final separator = part.indexOf('=');
      if (separator <= 0 || separator == part.length - 1) {
        throw SchedulingValidationException('Malformed rule part: "$part"');
      }
      final key = part.substring(0, separator).toUpperCase();
      final value = part.substring(separator + 1).toUpperCase();
      if (!seen.add(key)) {
        throw SchedulingValidationException('Duplicate rule part: $key');
      }

      switch (key) {
        case 'FREQ':
          frequency = _parseFrequency(value);
        case 'INTERVAL':
          interval = _parsePositiveInt(key, value);
        case 'COUNT':
          count = _parsePositiveInt(key, value);
        case 'UNTIL':
          untilUtc = _parseUntil(value);
        case 'BYDAY':
          byWeekday = _parseByDay(value);
        default:
          throw SchedulingValidationException('Unsupported rule part: $key');
      }
    }

    if (frequency == null) {
      throw const SchedulingValidationException(
        'Recurrence rule requires FREQ',
      );
    }
    if (byWeekday != null && frequency != RecurrenceFrequency.weekly) {
      throw const SchedulingValidationException(
        'BYDAY is only supported for weekly rules',
      );
    }

    return RecurrenceRule._(
      frequency: frequency,
      interval: interval,
      count: count,
      untilUtc: untilUtc,
      byWeekday: byWeekday,
    );
  }

  /// The repetition unit.
  final RecurrenceFrequency frequency;

  /// The number of units between occurrences; always at least 1.
  final int interval;

  /// The maximum number of occurrences, counted from the series start.
  final int? count;

  /// The inclusive UTC instant after which no occurrence may start.
  final DateTime? untilUtc;

  /// Weekly weekdays as `DateTime.monday` .. `DateTime.sunday`, or null.
  final Set<int>? byWeekday;

  static RecurrenceFrequency _parseFrequency(String value) {
    switch (value) {
      case 'DAILY':
        return RecurrenceFrequency.daily;
      case 'WEEKLY':
        return RecurrenceFrequency.weekly;
      case 'MONTHLY':
        return RecurrenceFrequency.monthly;
      default:
        throw SchedulingValidationException('Unsupported FREQ: $value');
    }
  }

  static int _parsePositiveInt(String key, String value) {
    final parsed = int.tryParse(value);
    if (parsed == null || parsed <= 0) {
      throw SchedulingValidationException('$key must be a positive integer');
    }
    return parsed;
  }

  static DateTime _parseUntil(String value) {
    if (!value.endsWith('Z')) {
      throw const SchedulingValidationException('UNTIL must be a UTC instant');
    }
    final iso = DateTime.tryParse(value);
    if (iso != null && iso.isUtc) return iso;

    final basic = RegExp(r'^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})Z$')
        .firstMatch(value);
    if (basic != null) {
      final [year, month, day, hour, minute, second] = [
        for (var i = 1; i <= 6; i++) int.parse(basic.group(i)!),
      ];
      return DateTime.utc(year, month, day, hour, minute, second);
    }

    throw SchedulingValidationException('Invalid UNTIL: $value');
  }

  static Set<int> _parseByDay(String value) {
    const weekdays = <String, int>{
      'MO': DateTime.monday,
      'TU': DateTime.tuesday,
      'WE': DateTime.wednesday,
      'TH': DateTime.thursday,
      'FR': DateTime.friday,
      'SA': DateTime.saturday,
      'SU': DateTime.sunday,
    };

    final days = <int>{};
    for (final token in value.split(',')) {
      final day = weekdays[token];
      if (day == null) {
        throw SchedulingValidationException('Invalid BYDAY value: $token');
      }
      days.add(day);
    }
    return Set.unmodifiable(days);
  }
}

/// The hard cap on recurrence periods examined by [expandOccurrences].
const int _maxExpansionIterations = 10000;

/// Expands [rule] into the occurrences whose instant falls in `[from, to)`,
/// ordered from earliest to latest.
///
/// [seriesStart] is the local wall clock of the first occurrence. Expansion
/// happens in [time]'s zone (the machine zone by default), so the wall clock is
/// preserved across DST transitions; each result is a local [DateTime] in that
/// zone. `COUNT` is counted from the series start, including occurrences
/// before [from], and `UNTIL` is inclusive. At most [limit] occurrences are
/// returned.
///
/// Weekly rules are expanded in Monday-first weeks; for rules without
/// `BYDAY` the occurrence keeps the series start weekday.
///
/// Throws [SchedulingValidationException] for a non-positive [limit] or when
/// the range lies beyond the bounded expansion, instead of looping forever.
List<DateTime> expandOccurrences({
  required DateTime seriesStart,
  required RecurrenceRule rule,
  required DateTime from,
  required DateTime to,
  int limit = 100,
  SchedulingTime? time,
}) {
  if (limit <= 0) {
    throw const SchedulingValidationException('limit must be positive');
  }

  final clock = time ?? SchedulingTime();
  final start = clock.toLocal(seriesStart);
  final results = <DateTime>[];
  var emitted = 0;
  var iterations = 0;

  for (var period = 0; ; period++) {
    if (iterations++ >= _maxExpansionIterations) {
      throw const SchedulingValidationException(
        'Recurrence expansion exceeded the safety cap',
      );
    }

    for (final candidate in _candidatesForPeriod(clock, start, rule, period)) {
      if (candidate.isBefore(start)) continue;
      final count = rule.count;
      if (count != null && emitted >= count) return results;
      final until = rule.untilUtc;
      if (until != null && candidate.isAfter(until)) return results;

      emitted++;
      if (candidate.isBefore(from)) continue;
      if (!candidate.isBefore(to)) return results;

      results.add(candidate);
      if (results.length >= limit) return results;
    }
  }
}

/// The ordered wall-clock occurrences of one recurrence period.
///
/// A monthly period whose day does not exist in the target month yields no
/// candidate (iCalendar semantics), so it neither appears nor counts.
List<DateTime> _candidatesForPeriod(
  SchedulingTime clock,
  DateTime start,
  RecurrenceRule rule,
  int period,
) {
  switch (rule.frequency) {
    case RecurrenceFrequency.daily:
      return [clock.addLocalDays(start, period * rule.interval)];

    case RecurrenceFrequency.weekly:
      final weekdays = rule.byWeekday;
      if (weekdays == null) {
        return [clock.addLocalDays(start, period * 7 * rule.interval)];
      }
      final sorted = weekdays.toList()..sort();
      final monday = clock.addLocalDays(
        start,
        period * 7 * rule.interval - (start.weekday - DateTime.monday),
      );
      return [
        for (final weekday in sorted)
          clock.addLocalDays(monday, weekday - DateTime.monday),
      ];

    case RecurrenceFrequency.monthly:
      final candidate = clock.addLocalMonths(start, period * rule.interval);
      return candidate == null ? const [] : [candidate];
  }
}
