import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/filesystem/fnv1a_checksum.dart';

void main() {
  group('Fnv1aChecksum', () {
    test('matches the FNV-1a 64-bit reference vectors', () {
      expect(Fnv1aChecksum.ofBytes(const []), 'cbf29ce484222325');
      expect(Fnv1aChecksum.ofBytes(utf8.encode('a')), 'af63dc4c8601ec8c');
      expect(Fnv1aChecksum.ofBytes(utf8.encode('hello')), 'a430d84680aabd0b');
      expect(Fnv1aChecksum.ofBytes(utf8.encode('foobar')), '85944171f73967e8');
    });

    test('always renders 16 unsigned lowercase hex digits', () {
      final inputs = <List<int>>[
        const [0xff],
        const [0x80, 0x00],
        List.filled(64, 0xab),
      ];
      for (final bytes in inputs) {
        final checksum = Fnv1aChecksum.ofBytes(bytes);
        expect(checksum, matches(RegExp(r'^[0-9a-f]{16}$')));
        expect(checksum, isNot(contains('-')));
      }
    });
  });
}
