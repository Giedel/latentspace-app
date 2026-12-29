const List<String> _monthNames = [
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

/// A short label for when something happened, such as "5 min ago",
/// "Yesterday · 09:05" or "3 Dec 2025".
///
/// [now] is injectable so tests get deterministic output.
String friendlyTimestamp(DateTime value, {DateTime? now}) {
  final local = value.toLocal();
  final current = (now ?? DateTime.now()).toLocal();
  final difference = current.difference(local);

  if (difference.isNegative || difference.inMinutes < 1) return 'Just now';
  if (difference.inMinutes < 60) return '${difference.inMinutes} min ago';
  if (_isSameDay(local, current)) return 'Today · ${_timeOf(local)}';
  final yesterday = DateTime(current.year, current.month, current.day - 1);
  if (_isSameDay(local, yesterday)) return 'Yesterday · ${_timeOf(local)}';
  final month = _monthNames[local.month - 1];
  if (local.year == current.year) {
    return '${local.day} $month · ${_timeOf(local)}';
  }
  return '${local.day} $month ${local.year}';
}

/// The exact local date and time, such as "3 Dec 2025 · 09:05", for details.
String fullTimestamp(DateTime value) {
  final local = value.toLocal();
  return '${local.day} ${_monthNames[local.month - 1]} ${local.year} · '
      '${_timeOf(local)}';
}

bool _isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

String _timeOf(DateTime value) {
  String two(int number) => number.toString().padLeft(2, '0');
  return '${two(value.hour)}:${two(value.minute)}';
}
