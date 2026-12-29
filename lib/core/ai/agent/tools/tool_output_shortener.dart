import 'dart:convert';
import 'dart:math';

/// Shortens a tool result to about [maxChars] characters of JSON.
///
/// Cuts the longest text, such as the content of a page or note, and keeps the
/// other fields. The end of that text stays too, because it can hold the marker
/// that closes untrusted content. When that is not enough, the JSON itself is
/// cut and returned as a string.
Object shortenToolOutput(Map<String, Object?> output, int maxChars) {
  final encoded = jsonEncode(output);
  if (encoded.length <= maxChars) return output;

  MapEntry<String, String>? longest;
  for (final MapEntry(:key, :value) in output.entries) {
    if (value is String && value.length > (longest?.value.length ?? 0)) {
      longest = MapEntry(key, value);
    }
  }
  if (longest != null) {
    final text = longest.value;
    // Line breaks and quotes take two characters in JSON.
    final escapedLength = jsonEncode(text).length - 2;
    final escaping = escapedLength / text.length;
    final others = encoded.length - escapedLength;
    final room = ((maxChars - others) / escaping).floor() - _cutNote.length;
    if (room >= _keptEnd * 2) {
      final head = _cut(text, 0, room - _keptEnd);
      final tail = _cut(text, text.length - _keptEnd, text.length);
      return {...output, longest.key: '$head$_cutNote$tail'};
    }
  }
  return '${_cut(encoded, 0, max(0, maxChars - 1))}…';
}

const _keptEnd = 60;
const _cutNote = ' [… cut here: this part was not read …] ';

/// Never splits a character that takes two code units.
String _cut(String text, int start, int end) {
  bool splits(int index) =>
      index > 0 &&
      index < text.length &&
      text.codeUnitAt(index) & 0xfc00 == 0xdc00;
  return text.substring(
    splits(start) ? start + 1 : start,
    splits(end) ? end - 1 : end,
  );
}
