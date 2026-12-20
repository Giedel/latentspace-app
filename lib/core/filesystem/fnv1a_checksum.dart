/// FNV-1a 64-bit checksum used for accidental-change detection.
///
/// This is not a cryptographic hash: it detects accidental changes such as a
/// truncated write or a modified file, but it does not protect against a
/// deliberate collision. Never describe its output as cryptographic.
abstract final class Fnv1aChecksum {
  static const int _offsetBasis = 0xcbf29ce484222325;
  static const int _prime = 0x100000001b3;
  static const int _mask = 0xFFFFFFFFFFFFFFFF;

  /// Returns the checksum of [bytes] as exactly 16 lowercase hex digits.
  static String ofBytes(List<int> bytes) {
    var hash = _offsetBasis;
    for (final byte in bytes) {
      hash ^= byte;
      hash = (hash * _prime) & _mask;
    }
    // Dart ints are signed, so a 64-bit hash with the top bit set renders as a
    // negative number from toRadixString. Format both halves unsigned so every
    // checksum is exactly 16 lowercase hex digits.
    final high = (hash >> 32) & 0xffffffff;
    final low = hash & 0xffffffff;
    return '${high.toRadixString(16).padLeft(8, '0')}'
        '${low.toRadixString(16).padLeft(8, '0')}';
  }
}
