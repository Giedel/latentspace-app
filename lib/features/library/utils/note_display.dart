/// Display helpers for the Library's note entries.
///
/// They are pure functions so list rendering stays deterministic and testable
/// without a widget tree.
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

const int _previewMaxLength = 140;

/// One-line preview of [content]: whitespace collapsed and truncated.
String notePreview(String content, {int maxLength = _previewMaxLength}) {
  final normalized = content.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (normalized.length <= maxLength) return normalized;
  final cut = normalized.substring(0, maxLength).trimRight();
  return '$cut…';
}

/// Short, human-readable label for when a note was last updated.
///
/// [now] is injectable so tests get deterministic output.
String formatNoteUpdatedAt(DateTime value, {DateTime? now}) {
  final local = value.toLocal();
  final current = (now ?? DateTime.now()).toLocal();
  final difference = current.difference(local);

  if (difference.isNegative || difference.inMinutes < 1) return 'Just now';
  if (difference.inMinutes < 60) return '${difference.inMinutes} min ago';
  if (_sameDay(local, current)) return 'Today · ${_timeOf(local)}';
  if (_sameDay(local, current.subtract(const Duration(days: 1)))) {
    return 'Yesterday · ${_timeOf(local)}';
  }
  final month = _monthNames[local.month - 1];
  if (local.year == current.year) {
    return '${local.day} $month · ${_timeOf(local)}';
  }
  return '${local.day} $month ${local.year}';
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

String _timeOf(DateTime value) {
  String two(int number) => number.toString().padLeft(2, '0');
  return '${two(value.hour)}:${two(value.minute)}';
}
