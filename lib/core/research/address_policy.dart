import 'dart:io';

/// Decides whether the research fetch service may contact an address.
///
/// Only globally routable unicast addresses are allowed. The check fails
/// closed: every address of a host must be public before a request is made.
/// This blocks the SSRF targets the fetcher must never reach, including
/// loopback, private, link-local, multicast, unspecified and IPv4-mapped IPv6
/// addresses.
class AddressPolicy {
  const AddressPolicy();

  /// Whether [address] must not be contacted.
  bool isBlocked(InternetAddress address) {
    final bytes = address.rawAddress;
    if (bytes.length == 4) {
      return _isBlockedIpv4(bytes);
    }
    if (bytes.length == 16) {
      return _isBlockedIpv6(bytes);
    }
    return true;
  }

  static bool _isBlockedIpv4(List<int> bytes) {
    final value = _ipv4Value(bytes);
    for (final range in _nonPublicIpv4Ranges) {
      if (_inIpv4Range(value, range.$1, range.$2)) {
        return true;
      }
    }
    return false;
  }

  static bool _isBlockedIpv6(List<int> bytes) {
    if (_isUnspecified(bytes) || _isIpv6Loopback(bytes)) {
      return true;
    }
    // ::/96, deprecated IPv4-compatible addresses, can reach IPv4 on some
    // systems; block them all (this also covers :: and ::1).
    if (bytes.take(12).every((byte) => byte == 0)) {
      return true;
    }
    if (_isIpv4Mapped(bytes)) {
      return true;
    }
    if (_isIpv4Translated(bytes)) {
      return _isBlockedIpv4(bytes.sublist(12, 16));
    }
    if (_isNat64(bytes)) {
      return _isBlockedIpv4(bytes.sublist(12, 16));
    }
    if (_is6to4(bytes)) {
      return _isBlockedIpv4(bytes.sublist(2, 6));
    }
    // 64:ff9b:1::/48 local-use NAT64.
    if (bytes[0] == 0x00 &&
        bytes[1] == 0x64 &&
        bytes[2] == 0xFF &&
        bytes[3] == 0x9B &&
        bytes[4] == 0x00 &&
        bytes[5] == 0x01) {
      return true;
    }
    // fc00::/7 unique-local.
    if ((bytes[0] & 0xFE) == 0xFC) {
      return true;
    }
    // fe80::/10 link-local.
    if (bytes[0] == 0xFE && (bytes[1] & 0xC0) == 0x80) {
      return true;
    }
    // fec0::/10 deprecated site-local.
    if (bytes[0] == 0xFE && (bytes[1] & 0xC0) == 0xC0) {
      return true;
    }
    // 2001::/32 Teredo.
    if (bytes[0] == 0x20 &&
        bytes[1] == 0x01 &&
        bytes[2] == 0x00 &&
        bytes[3] == 0x00) {
      return true;
    }
    // ff00::/8 multicast.
    if (bytes[0] == 0xFF) {
      return true;
    }
    // 2001:db8::/32 documentation.
    if (bytes[0] == 0x20 &&
        bytes[1] == 0x01 &&
        bytes[2] == 0x0D &&
        bytes[3] == 0xB8) {
      return true;
    }
    return false;
  }

  static int _ipv4Value(List<int> bytes) =>
      (bytes[0] << 24) | (bytes[1] << 16) | (bytes[2] << 8) | bytes[3];

  static bool _inIpv4Range(int value, int base, int prefixLength) {
    final mask = prefixLength == 0
        ? 0
        : (0xFFFFFFFF << (32 - prefixLength)) & 0xFFFFFFFF;
    return (value & mask) == (base & mask);
  }

  static int _v4(int a, int b, int c, int d) =>
      (a << 24) | (b << 16) | (c << 8) | d;

  static bool _isUnspecified(List<int> bytes) => bytes.every((b) => b == 0);

  static bool _isIpv6Loopback(List<int> bytes) {
    for (var i = 0; i < 15; i++) {
      if (bytes[i] != 0) {
        return false;
      }
    }
    return bytes[15] == 1;
  }

  static bool _isIpv4Mapped(List<int> bytes) {
    for (var i = 0; i < 10; i++) {
      if (bytes[i] != 0) {
        return false;
      }
    }
    return bytes[10] == 0xFF && bytes[11] == 0xFF;
  }

  /// `::ffff:0:0:0/96`, IPv4-translated addresses (last 4 bytes are IPv4).
  static bool _isIpv4Translated(List<int> bytes) {
    for (var i = 0; i < 8; i++) {
      if (bytes[i] != 0) return false;
    }
    if (bytes[8] != 0xFF || bytes[9] != 0xFF) return false;
    return bytes[10] == 0 && bytes[11] == 0;
  }

  static bool _isNat64(List<int> bytes) {
    if (bytes[0] != 0x00 || bytes[1] != 0x64) return false;
    if (bytes[2] != 0xFF || bytes[3] != 0x9B) return false;
    for (var i = 4; i < 12; i++) {
      if (bytes[i] != 0) return false;
    }
    return true;
  }

  static bool _is6to4(List<int> bytes) =>
      bytes[0] == 0x20 && bytes[1] == 0x02;

  /// Ranges that are not globally routable unicast IPv4.
  static final List<(int, int)> _nonPublicIpv4Ranges = [
    (_v4(0, 0, 0, 0), 8), // "This network".
    (_v4(10, 0, 0, 0), 8), // Private.
    (_v4(100, 64, 0, 0), 10), // Shared address space (CGNAT).
    (_v4(127, 0, 0, 0), 8), // Loopback.
    (_v4(169, 254, 0, 0), 16), // Link-local.
    (_v4(172, 16, 0, 0), 12), // Private.
    (_v4(192, 0, 0, 0), 24), // IETF protocol assignments.
    (_v4(192, 0, 2, 0), 24), // Documentation (TEST-NET-1).
    (_v4(192, 88, 99, 0), 24), // 6to4 relay anycast.
    (_v4(192, 168, 0, 0), 16), // Private.
    (_v4(198, 18, 0, 0), 15), // Benchmarking.
    (_v4(198, 51, 100, 0), 24), // Documentation (TEST-NET-2).
    (_v4(203, 0, 113, 0), 24), // Documentation (TEST-NET-3).
    (_v4(224, 0, 0, 0), 4), // Multicast.
    (_v4(240, 0, 0, 0), 4), // Reserved and broadcast.
  ];
}
