import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/memory/memory_errors.dart';
import 'package:latentspace/core/memory/memory_models.dart';
import 'package:latentspace/core/memory/memory_policy.dart';

/// Matches a typed memory failure with [code].
Matcher throwsMemory(MemoryErrorCode code) =>
    throwsA(isA<MemoryException>().having((error) => error.code, 'code', code));

// Synthetic fixtures are assembled at runtime so secret scanners do not flag
// this test file while the policy still sees the full value.
String joinParts(List<String> parts) => parts.join();
String joinSegments(List<List<String>> segments) =>
    segments.map(joinParts).join('.');

void main() {
  const policy = MemoryPolicy();

  group('normalizeValue', () {
    test('trims outer whitespace', () {
      expect(
        policy.normalizeValue('  Prefers dark mode \n'),
        'Prefers dark mode',
      );
    });

    test('unifies line endings and strips trailing line whitespace', () {
      expect(
        policy.normalizeValue('first  \r\nsecond\r\n\r\nthird  '),
        'first\nsecond\n\nthird',
      );
      expect(policy.normalizeValue('a\rb'), 'a\nb');
    });

    test('keeps internal spacing, tabs and blank lines', () {
      expect(policy.normalizeValue('a\tb\n\nc'), 'a\tb\n\nc');
    });

    test('is idempotent', () {
      final once = policy.normalizeValue('  mixed\r\ncontent  ');
      expect(policy.normalizeValue(once), once);
    });

    test('rejects empty and whitespace-only values', () {
      expect(
        () => policy.normalizeValue(''),
        throwsMemory(MemoryErrorCode.emptyValue),
      );
      expect(
        () => policy.normalizeValue(' \n\t '),
        throwsMemory(MemoryErrorCode.emptyValue),
      );
    });

    test('accepts exactly 2000 characters and rejects 2001', () {
      final ok = 'a' * MemoryPolicy.maxValueLength;
      expect(policy.normalizeValue(ok), hasLength(2000));
      expect(
        () => policy.normalizeValue('a' * 2001),
        throwsMemory(MemoryErrorCode.valueTooLong),
      );
    });

    test('measures the limit after normalization', () {
      final value = '${'a' * 2000}   ';
      expect(policy.normalizeValue(value), hasLength(2000));
    });

    test('never echoes the value in the failure message', () {
      try {
        policy.normalizeValue('<b>super-secret-value</b>');
        fail('expected a MemoryException');
      } on MemoryException catch (error) {
        expect(error.toString(), isNot(contains('super-secret-value')));
      }
    });
  });

  group('credential detection', () {
    final rejected = <String>[
      joinParts(['pass', 'word: hunter2']),
      joinParts(['Pass', 'word = correct horse battery staple']),
      joinParts(['my api', '_key=abcd1234efgh']),
      joinParts(['api key: ', 'sk-l', 'ive-1234567890abcdef']),
      'token: ${joinParts(['8f14e45f', 'ceea167a', '5a36dedd', '4bea2543'])}',
      joinParts(['access ', 'token = abc.def.ghi']),
      joinParts(['{"pass', 'word": "', 'hunter2', '"}']),
      joinParts(['{"api', '_key":"', 'abcd1234', '"}']),
      joinParts(['"access', '_token": "', 'abc.def', '"}']),
      joinParts(['{"token": "', 't0k3n', '"}']),
      joinParts(['{"client', '_secret":"', 'shh', '"}']),
      joinParts(['{"refresh', '_token":"', 'r3fr3sh', '"}']),
      joinParts(['sk_', 'live_', '1234567890abcdef']),
      joinParts(['sk_', 'test_', '1234567890abcdef']),
      joinParts(['rk_', 'live_', '1234567890abcdef']),
      joinParts(['Authorization: Basic ', 'dXNlcjpwYXNz']),
      joinParts(['AUTHORIZATION: basic ', 'dXNlcjpwYXNz']),
      joinParts(['https://', 'user', ':', 'pass', '@example.com']),
      joinParts(['ftp://', 'alice', ':', 's3cret', '@files.example.com']),
      joinParts(['4111 1111 1111', ' 1111']), // Luhn-valid test number
      joinParts(['card num', 'ber: 5555555555554444']),
      joinParts(['recovery ', 'code: ABCD-EFGH-IJKL']),
      joinParts(['backup ', 'codes 1111-2222 3333-4444']),
      joinParts(['sk', '-1234567890abcdef1234']),
      joinParts(['ghp', '_1234567890abcdefghijklmnopqrstuvwx']),
      joinParts(['AKI', 'AIOSFODNN7EXAMPLE']),
      joinParts(['AIz', 'aSyA1234567890abcdefghijklmnopqrstuv']),
      joinParts(['xox', 'b-123456789012-abcdefghij']),
      joinParts(['Bear', 'er abcdef1234567890abcdef']),
      joinSegments([
        ['eyJhbGci', 'OiJIUzI1', 'NiJ9'],
        ['eyJzdWIi', 'OiIxMjM0', 'NTY3ODkw', 'In0'],
        ['dozjgNry', 'P4J3jVmN', 'Hl0w5N_X', 'gL0n3I9P', 'lFUP0THs', 'R8U'],
      ]),
      joinParts([
        '-----BEGIN RSA PRIVATE ',
        'KEY-----\nMIIEowIBAAKCAQEA\n-----END RSA PRIVATE ',
        'KEY-----',
      ]),
    ];

    for (final value in rejected) {
      test('rejects ${value.split('\n').first}', () {
        expect(
          () => policy.normalizeValue(value),
          throwsMemory(MemoryErrorCode.credentialLikeContent),
        );
      });
    }

    const accepted = <String>[
      'I prefer dark mode',
      'My password manager is Bitwarden',
      'The token expired yesterday and I need a new one',
      'Order number 4111 1111 1111 1112 is not a card',
      'Meeting at 10:30 on 2026-01-15',
      'My budget rule: save 20% of every salary',
      'The secret to good tea is boiling water',
      'The password to the garden is lost',
      'Basic authentication is described in the manual',
      'See https://example.com/docs for the schedule',
      'My api key is stored in a locked drawer',
    ];

    for (final value in accepted) {
      test('accepts "$value"', () {
        expect(policy.normalizeValue(value), value);
      });
    }
  });

  group('content shape', () {
    test('rejects HTML markup', () {
      for (final value in [
        '<b>bold</b>',
        'see <a href="x">link</a>',
        '<!-- c -->',
      ]) {
        expect(
          () => policy.normalizeValue(value),
          throwsMemory(MemoryErrorCode.htmlContent),
          reason: value,
        );
      }
    });

    test('accepts comparison signs that are not markup', () {
      expect(policy.normalizeValue('a < b and c > d'), 'a < b and c > d');
      expect(policy.normalizeValue('5 < 6'), '5 < 6');
    });

    test('rejects control characters', () {
      expect(
        () => policy.normalizeValue('hello\u0007world'),
        throwsMemory(MemoryErrorCode.controlCharacters),
      );
      expect(
        () => policy.normalizeValue('bell\u001b[0m'),
        throwsMemory(MemoryErrorCode.controlCharacters),
      );
    });

    test('keeps newlines and tabs', () {
      expect(policy.normalizeValue('a\tb\nc'), 'a\tb\nc');
    });

    test('rejects binary-ish content', () {
      expect(
        () => policy.normalizeValue('abc\u0000def'),
        throwsMemory(MemoryErrorCode.binaryContent),
      );
      expect(
        () => policy.normalizeValue('abc\uFFFDdef'),
        throwsMemory(MemoryErrorCode.binaryContent),
      );
    });

    test('rejects bidi override and isolate controls', () {
      for (final value in ['a\u202Eevil', 'b\u2066isolate', 'c\u200Fmark']) {
        expect(
          () => policy.normalizeValue(value),
          throwsMemory(MemoryErrorCode.controlCharacters),
          reason: value,
        );
      }
    });
  });

  group('hashing', () {
    test('is a lowercase hex SHA-256', () {
      expect(
        policy.hashOf('hello'),
        '2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824',
      );
    });

    test('is deterministic and content dependent', () {
      expect(policy.hashOf('same'), policy.hashOf('same'));
      expect(policy.hashOf('same'), isNot(policy.hashOf('different')));
    });
  });

  group('sensitivity', () {
    test(
      'defaults to normal for facts, preferences, routines and profiles',
      () {
        for (final kind in [
          MemoryKind.fact,
          MemoryKind.preference,
          MemoryKind.routine,
          MemoryKind.profile,
        ]) {
          expect(
            policy.sensitivityFor(kind: kind, normalizedValue: 'likes tea'),
            MemorySensitivity.normal,
            reason: kind.wire,
          );
        }
      },
    );

    test('treats finance rules as sensitive', () {
      expect(
        policy.sensitivityFor(
          kind: MemoryKind.financeRule,
          normalizedValue: 'keep 3 months of runway',
        ),
        MemorySensitivity.sensitive,
      );
    });

    test('treats personal identifiers as sensitive', () {
      expect(
        policy.sensitivityFor(
          kind: MemoryKind.fact,
          normalizedValue: 'reach me at jane@example.com',
        ),
        MemorySensitivity.sensitive,
      );
      expect(
        policy.sensitivityFor(
          kind: MemoryKind.profile,
          normalizedValue: 'my phone is +1 (555) 010-2000',
        ),
        MemorySensitivity.sensitive,
      );
    });

    test('treats health, relationship and location content as sensitive', () {
      for (final value in [
        'takes daily medication for asthma',
        'married to Alex since 2024',
        'lives at 12 Main Street, Springfield',
      ]) {
        expect(
          policy.sensitivityFor(kind: MemoryKind.fact, normalizedValue: value),
          MemorySensitivity.sensitive,
          reason: value,
        );
      }
    });

    test('keeps a restricted request', () {
      expect(
        policy.sensitivityFor(
          kind: MemoryKind.fact,
          normalizedValue: 'plain fact',
          requested: MemorySensitivity.restricted,
        ),
        MemorySensitivity.restricted,
      );
    });

    test('never lets a request lower the computed level', () {
      expect(
        policy.sensitivityFor(
          kind: MemoryKind.financeRule,
          normalizedValue: 'plain',
          requested: MemorySensitivity.normal,
        ),
        MemorySensitivity.sensitive,
      );
    });

    test('raises to a requested level', () {
      expect(
        policy.sensitivityFor(
          kind: MemoryKind.fact,
          normalizedValue: 'plain',
          requested: MemorySensitivity.sensitive,
        ),
        MemorySensitivity.sensitive,
      );
    });
  });

  group('kind and origin parsing', () {
    test('maps every supported wire value', () {
      for (final kind in MemoryKind.values) {
        expect(policy.requireKind(kind.wire), kind);
      }
    });

    test('rejects an unknown kind', () {
      expect(
        () => policy.requireKind('dream'),
        throwsMemory(MemoryErrorCode.invalidKind),
      );
    });

    test('parses origins', () {
      expect(policy.requireOrigin('user'), MemoryOrigin.user);
      expect(policy.requireOrigin('agent'), MemoryOrigin.agent);
      expect(
        () => policy.requireOrigin('robot'),
        throwsMemory(MemoryErrorCode.invalidOrigin),
      );
    });
  });

  group('source', () {
    test('trims the label and id', () {
      final source = policy.validateSource(
        const MemorySource(
          type: MemorySourceType.notes,
          id: ' note-1 ',
          label: ' Grocery list ',
        ),
      );
      expect(source.label, 'Grocery list');
      expect(source.id, 'note-1');
    });

    test('rejects an empty or whitespace-only label', () {
      for (final label in ['', '   ']) {
        expect(
          () => policy.validateSource(
            MemorySource(type: MemorySourceType.user, label: label),
          ),
          throwsMemory(MemoryErrorCode.invalidSource),
        );
      }
    });

    test('rejects an empty id when one is given', () {
      expect(
        () => policy.validateSource(
          const MemorySource(
            type: MemorySourceType.notes,
            id: '  ',
            label: 'Notes',
          ),
        ),
        throwsMemory(MemoryErrorCode.invalidSource),
      );
    });

    test('rejects an overlong label', () {
      expect(
        () => policy.validateSource(
          MemorySource(
            type: MemorySourceType.user,
            label: 'a' * (MemoryPolicy.maxSourceLabelLength + 1),
          ),
        ),
        throwsMemory(MemoryErrorCode.invalidSource),
      );
    });

    test('rejects an overlong id', () {
      expect(
        () => policy.validateSource(
          MemorySource(
            type: MemorySourceType.notes,
            id: 'a' * (MemoryPolicy.maxSourceIdLength + 1),
            label: 'Notes',
          ),
        ),
        throwsMemory(MemoryErrorCode.invalidSource),
      );
    });

    test('rejects unsafe or credential-like labels and ids', () {
      final secret = joinParts(['pass', 'word: hunter2']);
      for (final label in [
        'Label\u0000x',
        'Label\u0001x',
        '<b>Label</b>',
        secret,
        'https://${joinParts(['user', ':', 'pass'])}@example.com',
      ]) {
        expect(
          () => policy.validateSource(
            MemorySource(type: MemorySourceType.user, label: label),
          ),
          throwsMemory(MemoryErrorCode.invalidSource),
          reason: label,
        );
      }
      for (final id in [
        'id\u0000x',
        'id\nx',
        '<b>id</b>',
        secret,
        joinParts(['sk-', '1234567890', 'abcdef1234']),
      ]) {
        expect(
          () => policy.validateSource(
            MemorySource(type: MemorySourceType.notes, id: id, label: 'Notes'),
          ),
          throwsMemory(MemoryErrorCode.invalidSource),
          reason: id,
        );
      }
    });
  });

  group('memory key', () {
    test('keeps null', () {
      expect(policy.normalizeMemoryKey(null), isNull);
    });

    test('lowercases, trims and collapses separators', () {
      expect(
        policy.normalizeMemoryKey('  Favorite   Drink  '),
        'favorite-drink',
      );
      expect(policy.normalizeMemoryKey('user.name:theme'), 'user.name:theme');
    });

    test('rejects an empty key', () {
      expect(
        () => policy.normalizeMemoryKey('  ??  '),
        throwsMemory(MemoryErrorCode.invalidKey),
      );
    });

    test('rejects an overlong key', () {
      expect(
        () => policy.normalizeMemoryKey('a' * (MemoryPolicy.maxKeyLength + 1)),
        throwsMemory(MemoryErrorCode.invalidKey),
      );
    });

    test('rejects control, NUL, HTML and credential-like keys', () {
      final secret = joinParts(['pass', 'word: hunter2']);
      for (final key in [
        'key\u0000x',
        'key\nx',
        'key\tx',
        '<b>key</b>',
        secret,
        joinParts(['sk_', 'live_', '1234567890abcdef']),
      ]) {
        expect(
          () => policy.normalizeMemoryKey(key),
          throwsMemory(MemoryErrorCode.invalidKey),
          reason: key,
        );
      }
    });
  });

  group('tags', () {
    test('normalizes, deduplicates and keeps order', () {
      expect(policy.normalizeTags(['  Food ', '#food', 'Quick  Meal']), [
        'food',
        'quick-meal',
      ]);
    });

    test('rejects an empty tag', () {
      expect(
        () => policy.normalizeTags(['ok', '   ']),
        throwsMemory(MemoryErrorCode.invalidTag),
      );
    });

    test('rejects an overlong tag', () {
      expect(
        () => policy.normalizeTags(['a' * (MemoryPolicy.maxTagLength + 1)]),
        throwsMemory(MemoryErrorCode.invalidTag),
      );
    });

    test('rejects too many tags', () {
      final tags = [for (var i = 0; i <= MemoryPolicy.maxTags; i++) 'tag-$i'];
      expect(
        () => policy.normalizeTags(tags),
        throwsMemory(MemoryErrorCode.invalidTag),
      );
    });

    test('rejects NUL, control, HTML and credential-like tags', () {
      final secret = joinParts(['pass', 'word: hunter2']);
      for (final tag in [
        'tag\u0000x',
        'tag\u0001x',
        'tag\nx',
        '<b>tag</b>',
        secret,
        joinParts(['Authorization: Basic ', 'dXNlcjpwYXNz']),
      ]) {
        expect(
          () => policy.normalizeTags([tag]),
          throwsMemory(MemoryErrorCode.invalidTag),
          reason: tag,
        );
      }
    });
  });

  group('confidence and expiry', () {
    test('accepts the full 0.0 to 1.0 range', () {
      expect(policy.validateConfidence(0), 0);
      expect(policy.validateConfidence(0.5), 0.5);
      expect(policy.validateConfidence(1), 1);
    });

    test('rejects out-of-range confidence', () {
      for (final value in [-0.01, 1.01, double.nan]) {
        expect(
          () => policy.validateConfidence(value),
          throwsMemory(MemoryErrorCode.invalidConfidence),
          reason: '$value',
        );
      }
    });

    test('rejects an expiry in the past', () {
      final now = DateTime.utc(2026, 1, 15, 12);
      expect(
        () => policy.validateExpiry(
          now.subtract(const Duration(seconds: 1)),
          now,
        ),
        throwsMemory(MemoryErrorCode.invalidExpiry),
      );
      expect(policy.validateExpiry(now, now), now);
      expect(
        policy.validateExpiry(now.add(const Duration(days: 1)), now),
        now.add(const Duration(days: 1)),
      );
      expect(policy.validateExpiry(null, now), isNull);
    });
  });

  group('links', () {
    MemoryLinkInput link(String targetType, String targetId) => MemoryLinkInput(
      targetType: targetType,
      targetId: targetId,
      relationship: MemoryLinkRelationship.mentions,
    );

    test('trims targets and keeps order', () {
      final links = policy.validateLinks([link(' note ', ' n-1 ')]);
      expect(links.single.targetType, 'note');
      expect(links.single.targetId, 'n-1');
    });

    test('rejects empty targets', () {
      for (final bad in [link('', 'id'), link('note', '  ')]) {
        expect(
          () => policy.validateLinks([bad]),
          throwsMemory(MemoryErrorCode.invalidLink),
        );
      }
    });

    test('rejects too many links', () {
      final links = [
        for (var i = 0; i <= MemoryPolicy.maxLinks; i++) link('note', 'n-$i'),
      ];
      expect(
        () => policy.validateLinks(links),
        throwsMemory(MemoryErrorCode.invalidLink),
      );
    });

    test('rejects unsafe or credential-like link targets', () {
      final secret = joinParts(['pass', 'word: hunter2']);
      final bad = [
        link('ty\u0000pe', 'id'),
        link('type', 'id\u0000'),
        link('type', 'id\nx'),
        link('<b>type</b>', 'id'),
        link('type', secret),
        link('type', 'https://${joinParts(['u', ':', 'p'])}@example.com'),
      ];
      for (final value in bad) {
        expect(
          () => policy.validateLinks([value]),
          throwsMemory(MemoryErrorCode.invalidLink),
          reason: '${value.targetType}-${value.targetId}',
        );
      }
    });
  });

  group('workspace id', () {
    test('keeps null and blank as the global scope', () {
      expect(policy.validateWorkspaceId(null), isNull);
      expect(policy.validateWorkspaceId('   '), isNull);
    });

    test('trims a safe id', () {
      expect(policy.validateWorkspaceId('  ws-1:a.b_c  '), 'ws-1:a.b_c');
    });

    test('rejects overlong, unsafe, control, NUL and credential-like ids', () {
      for (final bad in [
        'a' * (MemoryPolicy.maxWorkspaceIdLength + 1),
        'ws 1',
        'ws\u0000x',
        'ws\nx',
        'ws/1',
        '<b>ws</b>',
        joinParts(['sk_', 'live_', '1234567890abcdef']),
      ]) {
        expect(
          () => policy.validateWorkspaceId(bad),
          throwsMemory(MemoryErrorCode.invalidWorkspace),
          reason: bad,
        );
      }
    });
  });

  group('event reason', () {
    test('keeps a short safe reason', () {
      expect(
        policy.sanitizeEventReason('source archived', fallback: 'suspended'),
        'source archived',
      );
    });

    test('falls back for empty, oversized, unsafe or credential reasons', () {
      final secret = joinParts(['pass', 'word: hunter2']);
      for (final reason in [
        '   ',
        'a' * (MemoryPolicy.maxEventReasonLength + 1),
        'reason\u0000x',
        'reason\nx',
        '<b>reason</b>',
        secret,
      ]) {
        expect(
          policy.sanitizeEventReason(reason, fallback: 'suspended'),
          'suspended',
          reason: reason,
        );
      }
    });
  });
}
