import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/research/address_policy.dart';

void main() {
  const policy = AddressPolicy();

  group('AddressPolicy IPv4', () {
    test('allows public unicast addresses', () {
      expect(policy.isBlocked(InternetAddress('93.184.216.34')), isFalse);
      expect(policy.isBlocked(InternetAddress('8.8.8.8')), isFalse);
    });

    test('blocks loopback, private, link-local, multicast and unspecified', () {
      const blocked = [
        '127.0.0.1',
        '127.255.255.254',
        '10.0.0.1',
        '172.16.0.1',
        '172.31.255.255',
        '192.168.0.1',
        '169.254.1.1',
        '224.0.0.1',
        '239.255.255.250',
        '0.0.0.0',
        '255.255.255.255',
      ];

      for (final address in blocked) {
        expect(
          policy.isBlocked(InternetAddress(address)),
          isTrue,
          reason: '$address must be blocked',
        );
      }
    });

    test('blocks shared, benchmark and documentation ranges', () {
      const blocked = [
        '100.64.0.1',
        '198.18.0.1',
        '192.0.2.1',
        '198.51.100.1',
        '203.0.113.1',
      ];

      for (final address in blocked) {
        expect(
          policy.isBlocked(InternetAddress(address)),
          isTrue,
          reason: '$address must be blocked',
        );
      }
    });

    test('does not block neighbouring public addresses', () {
      expect(policy.isBlocked(InternetAddress('11.0.0.1')), isFalse);
      expect(policy.isBlocked(InternetAddress('172.32.0.1')), isFalse);
      expect(policy.isBlocked(InternetAddress('192.169.0.1')), isFalse);
    });
  });

  group('AddressPolicy IPv6', () {
    test(
      'blocks loopback, unique-local, link-local, multicast and unspecified',
      () {
        const blocked = [
          '::',
          '::1',
          '::8.8.8.8',
          'fc00::1',
          'fd12:3456::1',
          'fe80::1',
          'ff02::1',
          '2001:db8::1',
        ];

        for (final address in blocked) {
          expect(
            policy.isBlocked(InternetAddress(address)),
            isTrue,
            reason: '$address must be blocked',
          );
        }
      },
    );

    test('allows public IPv6 addresses', () {
      expect(
        policy.isBlocked(InternetAddress('2606:2800:220:1:248:1893:25c8:1946')),
        isFalse,
      );
    });

    test('blocks IPv4-mapped IPv6 addresses', () {
      expect(policy.isBlocked(InternetAddress('::ffff:10.0.0.1')), isTrue);
      expect(policy.isBlocked(InternetAddress('::ffff:127.0.0.1')), isTrue);
    });

    test('checks the IPv4 address embedded in NAT64', () {
      expect(policy.isBlocked(InternetAddress('64:ff9b::10.0.0.1')), isTrue);
      expect(policy.isBlocked(InternetAddress('64:ff9b::8.8.8.8')), isFalse);
    });

    test('checks the IPv4 address embedded in IPv4-translated', () {
      expect(policy.isBlocked(InternetAddress('::ffff:0:10.0.0.1')), isTrue);
      expect(policy.isBlocked(InternetAddress('::ffff:0:127.0.0.1')), isTrue);
      expect(policy.isBlocked(InternetAddress('::ffff:0:8.8.8.8')), isFalse);
    });

    test('blocks the local-use NAT64 prefix', () {
      expect(policy.isBlocked(InternetAddress('64:ff9b:1::1')), isTrue);
      expect(policy.isBlocked(InternetAddress('64:ff9b:1::8.8.8.8')), isTrue);
      expect(policy.isBlocked(InternetAddress('64:ff9b:2::1')), isFalse);
    });

    test('blocks deprecated site-local addresses', () {
      expect(policy.isBlocked(InternetAddress('fec0::1')), isTrue);
      expect(policy.isBlocked(InternetAddress('feff::1')), isTrue);
    });

    test('blocks Teredo addresses', () {
      expect(policy.isBlocked(InternetAddress('2001::1')), isTrue);
      expect(policy.isBlocked(InternetAddress('2001:0:4136:e378::1')), isTrue);
    });

    test('keeps public 2001 addresses allowed', () {
      expect(
        policy.isBlocked(InternetAddress('2001:4860:4860::8888')),
        isFalse,
      );
    });

    test('checks the IPv4 address embedded in 6to4', () {
      expect(policy.isBlocked(InternetAddress('2002:a00:1::1')), isTrue);
      expect(policy.isBlocked(InternetAddress('2002:808:808::1')), isFalse);
    });
  });
}
