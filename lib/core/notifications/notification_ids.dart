import 'dart:convert';

/// Derives notification ids from stable occurrence keys.
///
/// Android and iOS identify a scheduled notification by an integer id, and
/// scheduling an existing id replaces the previous notification instead of
/// adding a duplicate. The id therefore has to be stable across app restarts
/// and releases, which rules out [Object.hash] and [String.hashCode].
///
/// This is a 31-bit FNV-1a hash: deterministic on every run, and always a
/// positive value that fits the signed 32-bit id Android expects. Two
/// different keys can collide in theory; with a few dozen pending reminders
/// the chance is negligible, and a collision only replaces one notification.
int stableNotificationId(String occurrenceKey) {
  var hash = 0x811c9dc5;
  for (final byte in utf8.encode(occurrenceKey)) {
    hash ^= byte;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  final id = hash & 0x7fffffff;
  return id == 0 ? 1 : id;
}
