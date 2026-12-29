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

  /// Whether [text] names any day or date.
  static bool namesDay(String text) =>
      _day.hasMatch(text.toLowerCase()) || _dates.hasMatch(text);

  static bool isIn(String text) => _time.hasMatch(text.replaceAll(_dates, ' '));
}
