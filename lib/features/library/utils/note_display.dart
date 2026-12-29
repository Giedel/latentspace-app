import '../../../shared/friendly_time.dart';

/// Display helpers for the Library's note entries.
///
/// They are pure functions so list rendering stays deterministic and testable
/// without a widget tree.
const int _previewMaxLength = 140;

/// One-line preview of [content]: whitespace collapsed and truncated.
String notePreview(String content, {int maxLength = _previewMaxLength}) {
  final normalized = content.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (normalized.length <= maxLength) return normalized;
  final cut = normalized.substring(0, maxLength).trimRight();
  return '$cut…';
}

/// Short, human-readable label for when a note was last updated.
String formatNoteUpdatedAt(DateTime value, {DateTime? now}) =>
    friendlyTimestamp(value, now: now);
