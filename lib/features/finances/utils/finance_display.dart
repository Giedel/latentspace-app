import '../../../core/finance/finance_errors.dart';
import '../../../core/finance/finance_summary.dart';
import '../../../core/finance/money.dart';

const List<String> _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

const List<String> _shortMonthNames = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

const List<String> _weekdays = [
  'Mon',
  'Tue',
  'Wed',
  'Thu',
  'Fri',
  'Sat',
  'Sun',
];

/// The half-open UTC range of [month]: first instant inclusive, next month
/// exclusive. Only the year and month fields of [month] are used.
(DateTime, DateTime) financeMonthRange(DateTime month) => (
  DateTime.utc(month.year, month.month, 1),
  DateTime.utc(month.year, month.month + 1, 1),
);

/// Full month label such as `December 2026`.
String financeMonthLabel(DateTime month) =>
    '${_monthNames[month.month - 1]} ${month.year}';

/// Human label for a transaction day.
///
/// Near days read as "Today", "Yesterday" or "Tomorrow"; other days use the
/// short weekday, day and month, with the year only when it differs from
/// [now]'s year.
String financeDayLabel(DateTime day, {required DateTime now}) {
  if (_sameDay(day, now)) return 'Today';
  if (_sameDay(day, _addCalendarDays(now, -1))) return 'Yesterday';
  if (_sameDay(day, _addCalendarDays(now, 1))) return 'Tomorrow';
  final weekday = _weekdays[day.weekday - 1];
  final month = _shortMonthNames[day.month - 1];
  if (day.year == now.year) return '$weekday ${day.day} $month';
  return '$weekday ${day.day} $month ${day.year}';
}

/// Full date label such as `Tue 22 Dec 2026`, for form fields.
String financeDateLabel(DateTime day) =>
    '${_weekdays[day.weekday - 1]} ${day.day} '
    '${_shortMonthNames[day.month - 1]} ${day.year}';

/// The calendar day of [value], keeping its stored year, month and day.
///
/// Finance dates are calendar dates stored at UTC midnight; converting them
/// to a local zone could change the day, so only the fields are used.
DateTime financeDayOf(DateTime value) =>
    DateTime(value.year, value.month, value.day);

/// Formatted money such as `$1,234.56`.
String financeMoneyLabel(int minorUnits, String currency) =>
    Money(minorUnits: minorUnits, currency: currency).format();

/// Signed amount of a transaction row such as `+$12.00` or `−$12.00`.
String financeSignedAmount({
  required String kind,
  required int amountMinor,
  required String currency,
}) {
  final sign = kind == 'income' ? '+' : '−';
  return '$sign${financeMoneyLabel(amountMinor, currency)}';
}

/// A plain editable amount such as `12.34`, without symbol or grouping.
String financePlainAmount(int minorUnits, String currency) {
  final digits = Money.decimalDigitsFor(currency);
  var scale = 1;
  for (var i = 0; i < digits; i++) {
    scale *= 10;
  }
  final absolute = minorUnits.abs();
  final major = absolute ~/ scale;
  final minor = absolute % scale;
  final sign = minorUnits < 0 ? '-' : '';
  if (digits == 0) return '$sign$major';
  return '$sign$major.${minor.toString().padLeft(digits, '0')}';
}

/// Friendly text for a rejected money input.
String financeMoneyError(MoneyParseError error) {
  return switch (error) {
    MoneyParseError.empty => 'Enter an amount.',
    MoneyParseError.invalidCharacters => 'Use digits only, for example 12.34.',
    MoneyParseError.tooManyDecimals =>
      'That amount has too many decimals for the currency.',
    MoneyParseError.negativeNotAllowed => 'Enter an amount above zero.',
    MoneyParseError.outOfRange => 'That amount is too large.',
    MoneyParseError.invalidCurrency =>
      'Use a three-letter currency code such as USD.',
  };
}

/// The form error for an amount [text] in [currency], or null when valid.
String? financeAmountError(
  String text, {
  required String currency,
  bool allowZero = false,
}) {
  final result = Money.parse(text, currency: currency);
  switch (result) {
    case MoneyParseFailed(:final error):
      return financeMoneyError(error);
    case MoneyParsed(:final money):
      if (money.isZero && !allowZero) return 'Enter an amount above zero.';
      return null;
  }
}

/// The form error for a currency field, or null when valid.
String? financeCurrencyError(String text) {
  if (!Money.isWellFormedCurrency(text)) {
    return 'Use a three-letter currency code such as USD.';
  }
  return null;
}

/// One safe sentence for a failed finance write.
///
/// A [FinanceException] carries a message that contains no financial data;
/// anything else becomes [fallback] so raw errors never reach the UI.
String financeErrorMessage(Object error, String fallback) {
  if (error is FinanceException) return error.message;
  return fallback;
}

/// The remaining budget such as `$376.55 left`, or `$20.00 over`.
String financeBudgetRemainingLabel(BudgetProgress progress) {
  final remaining = progress.remainingMinor;
  if (remaining < 0) {
    return '${financeMoneyLabel(-remaining, progress.currency)} over';
  }
  return '${financeMoneyLabel(remaining, progress.currency)} left';
}

/// The budget badge: `Over`, a percentage, or `No limit` for a zero limit.
String financeBudgetPercentLabel(BudgetProgress progress) {
  if (progress.isOverBudget) return 'Over';
  final percent = progress.percent;
  return percent == null ? 'No limit' : '$percent%';
}

/// Progress bar value between 0 and 1.
double financeBudgetProgressValue(BudgetProgress progress) {
  final percent = progress.percent;
  if (percent == null) return progress.spentMinor > 0 ? 1 : 0;
  return (percent / 100).clamp(0.0, 1.0);
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

DateTime _addCalendarDays(DateTime day, int days) =>
    DateTime(day.year, day.month, day.day + days);
