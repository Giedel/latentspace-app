/// How often a bill comes back. The names are stored, so they must not change.
enum BillFrequency {
  weekly,
  monthly,
  yearly;

  static BillFrequency? tryParse(String name) => values.asNameMap()[name];
}

/// The due dates of a bill, counted from its first one.
///
/// All dates are UTC midnights that stand for calendar dates. Counting from the
/// first date keeps a bill of the 31st on the last day of shorter months and
/// back on the 31st after them.
class BillSchedule {
  BillSchedule({required DateTime first, required this.frequency})
    : first = DateTime.utc(first.year, first.month, first.day);

  final DateTime first;
  final BillFrequency frequency;

  /// The first due date that is later than [date].
  DateTime after(DateTime date) {
    var index = _indexNear(date);
    while (!_at(index).isAfter(date)) {
      index++;
    }
    return _at(index);
  }

  /// The due dates from [from] up to and not including [to].
  List<DateTime> between(DateTime from, DateTime to) {
    final dates = <DateTime>[];
    var date = after(from.subtract(const Duration(days: 1)));
    while (date.isBefore(to)) {
      dates.add(date);
      date = after(date);
    }
    return dates;
  }

  /// An index at or before the due date around [date].
  int _indexNear(DateTime date) {
    final index = switch (frequency) {
      BillFrequency.weekly => date.difference(first).inDays ~/ 7,
      BillFrequency.monthly =>
        (date.year - first.year) * 12 + date.month - first.month,
      BillFrequency.yearly => date.year - first.year,
    };
    return index <= 0 ? 0 : index - 1;
  }

  DateTime _at(int index) => switch (frequency) {
    BillFrequency.weekly => first.add(Duration(days: 7 * index)),
    BillFrequency.monthly => _inMonth(first.year, first.month + index),
    BillFrequency.yearly => _inMonth(first.year + index, first.month),
  };

  /// The first date's day in that month, or its last day when it is shorter.
  DateTime _inMonth(int year, int month) {
    final lastDay = DateTime.utc(year, month + 1, 0).day;
    return DateTime.utc(year, month, first.day > lastDay ? lastDay : first.day);
  }
}
