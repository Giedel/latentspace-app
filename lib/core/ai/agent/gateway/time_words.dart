/// A time of day. Not exact means it can be in the morning or the evening.
typedef ClockTime = ({int hour, int minute, bool isExact});

/// Recognises whether someone named a time of day.
///
/// A small model fills in a time nobody gave, so the application checks the
/// user's own words. English words only; any other number that is not part of a
/// date also counts, which covers "5 ng hapon" or "um 17 Uhr".
abstract final class TimeWords {
  static const _months =
      '(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*';

  static final _dates = RegExp(
    r'\b\d{4}-\d{2}-\d{2}\b|\b\d{1,2}/\d{1,2}(?:/\d{2,4})?\b|'
    r'\b\d{1,2}(?:st|nd|rd|th)\b|'
    '\\b$_months\\.? \\d{1,2}\\b|\\b\\d{1,2} $_months\\b|'
    r'\b20\d{2}\b',
    caseSensitive: false,
  );

  static final _time = RegExp(
    r'\d|\b(?:noon|midday|midnight|morning|afternoon|evening|tonight|night|'
    r'dawn|lunchtime|hours?|minutes?|all[ -]day|now|'
    r'two|three|four|five|six|seven|eight|nine|ten|eleven|twelve)\b',
    caseSensitive: false,
  );

  static const _weekdays = [
    ...['monday', 'tuesday', 'wednesday', 'thursday', 'friday'],
    ...['saturday', 'sunday'],
  ];
  static final _day = RegExp(
    '\\b(?:today|tonight|tomorrow|${_weekdays.join('|')})\\b',
  );
  static final _relativeDay = RegExp(
    r'\b(?:days?|weeks?|months?|weekend|yesterday|next|later|earlier)\b',
    caseSensitive: false,
  );
  static final _otherDay = RegExp(
    r"\b(?:next|last|before|after|every|weeks?|about)\b|day['’]s\b",
  );

  /// The one day [text] names, or null when it names none, several, or one that
  /// depends on other words, such as "the day before Friday".
  static DateTime? dayIn(String text, DateTime now) {
    final words = text.toLowerCase();
    final named = {for (final match in _day.allMatches(words)) match[0]!};
    if (named.length != 1 ||
        _otherDay.hasMatch(words) ||
        _dates.hasMatch(words)) {
      return null;
    }
    final offset = switch (named.single) {
      'today' || 'tonight' => 0,
      'tomorrow' => 1,
      // On a Friday, "Friday" can mean today or next week.
      final name => switch ((_weekdays.indexOf(name) + 1 - now.weekday) % 7) {
        0 => null,
        final days => days,
      },
    };
    return offset == null
        ? null
        : DateTime.utc(now.year, now.month, now.day + offset);
  }

  static final _clock = RegExp(
    r'\b(\d{1,2})(?::(\d{2}))?\s*([ap])\.?m\b|\b(\d{1,2}):(\d{2})\b|'
    r'\bat (\d{1,2})\b(?!:|\s*[ap]\.?m\b)|\b(noon|midday|midnight)\b',
  );

  /// Words that make a time something other than when an item starts.
  static final _notStart = RegExp(
    r'\b(?:ends?|ending|until|till|extend|longer|shorter|shorten|finish|from|'
    r'between|before|after|by|earlier|later|early|ahead|prior)\b',
  );

  /// The one time of day [text] names, or null when it names none or several, or
  /// when it may not be a start. For moving an item, only what follows the last
  /// "to" counts. Without am or pm, [ClockTime.isExact] is false.
  static ClockTime? timeIn(String text, {bool isMove = false}) {
    var words = text.toLowerCase().replaceAll(_dates, ' ');
    if (isMove) {
      final parts = words.split(RegExp(r'\bto\b'));
      // "Lunch to 1 pm and dinner to 7 pm" moves two items.
      if (parts.skip(1).where(_clock.hasMatch).length > 1) return null;
      words = parts.last;
    }
    if (_notStart.hasMatch(words)) return null;
    final found = _clock.allMatches(words).toList();
    if (found.length != 1) return null;
    final match = found.single;
    // "3 to 4 pm" names two times, and one of them only as a number.
    if (words
        .replaceRange(match.start, match.end, ' ')
        .contains(RegExp(r'\d'))) {
      return null;
    }
    if (match[7] case final word?) {
      return (hour: word == 'midnight' ? 0 : 12, minute: 0, isExact: true);
    }
    final hour = int.parse(match[1] ?? match[4] ?? match[6]!);
    final minute = int.parse(match[2] ?? match[5] ?? '0');
    if (hour > 23 || minute > 59 || match[3] != null && hour > 12) return null;
    return match[3] == null
        ? (hour: hour, minute: minute, isExact: hour == 0 || hour > 12)
        : (
            hour: hour % 12 + (match[3] == 'p' ? 12 : 0),
            minute: minute,
            isExact: true,
          );
  }

  /// Whether [text] names any day or date.
  static bool namesDay(String text) =>
      _day.hasMatch(text.toLowerCase()) ||
      _dates.hasMatch(text) ||
      _relativeDay.hasMatch(text);

  static bool isIn(String text) => _time.hasMatch(text.replaceAll(_dates, ' '));
}
