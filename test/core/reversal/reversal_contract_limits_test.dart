import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/reversal/reversal_handler.dart';
import 'package:latentspace/core/reversal/reversal_service.dart';

void main() {
  group('ReversalResult limits', () {
    test('accepts reason codes and messages at the limit', () {
      final result = ReversalResult.skipped(
        reasonCode: 'r' * 64,
        safeMessage: 'm' * 200,
      );

      expect(result.reasonCode, hasLength(64));
      expect(result.safeMessage, hasLength(200));
    });

    test('rejects an empty reason code', () {
      expect(
        () => ReversalResult.skipped(reasonCode: '', safeMessage: 'kept'),
        throwsAssertionError,
      );
    });

    test('rejects a reason code longer than 64 characters', () {
      expect(
        () =>
            ReversalResult.failed(reasonCode: 'r' * 65, safeMessage: 'failed'),
        throwsAssertionError,
      );
    });

    test('rejects an empty safe message', () {
      expect(
        () => ReversalResult.failed(reasonCode: 'r', safeMessage: ''),
        throwsAssertionError,
      );
    });

    test('rejects a safe message longer than 200 characters', () {
      expect(
        () => ReversalResult.skipped(reasonCode: 'r', safeMessage: 'm' * 201),
        throwsAssertionError,
      );
    });

    test('sanitizes an empty reason code to the fallback', () {
      expect(
        ReversalResult.sanitizeReasonCode(null),
        ReversalResult.fallbackReasonCode,
      );
      expect(
        ReversalResult.sanitizeReasonCode(''),
        ReversalResult.fallbackReasonCode,
      );
    });

    test('limits reason codes to 64 characters', () {
      expect(ReversalResult.sanitizeReasonCode('r' * 100), hasLength(64));
    });

    test('sanitizes an empty message to the fallback', () {
      expect(
        ReversalResult.sanitizeSafeMessage(null),
        ReversalResult.fallbackSafeMessage,
      );
      expect(
        ReversalResult.sanitizeSafeMessage(''),
        ReversalResult.fallbackSafeMessage,
      );
    });

    test('limits messages to 200 characters', () {
      expect(ReversalResult.sanitizeSafeMessage('m' * 300), hasLength(200));
    });

    test('keeps values that are already safe', () {
      expect(
        ReversalResult.sanitizeReasonCode('state_changed'),
        'state_changed',
      );
      expect(
        ReversalResult.sanitizeSafeMessage('The note changed.'),
        'The note changed.',
      );
    });
  });

  group('ReversalSummary bounds', () {
    test('accepts non-negative counters', () {
      const summary = ReversalSummary(
        reversed: 2,
        skipped: 1,
        failed: 1,
        unresolved: 1,
      );

      expect(summary.hasKeptActions, isTrue);
    });

    test('rejects negative counters', () {
      expect(() => ReversalSummary(reversed: -1), throwsAssertionError);
      expect(() => ReversalSummary(skipped: -1), throwsAssertionError);
      expect(() => ReversalSummary(failed: -1), throwsAssertionError);
      expect(() => ReversalSummary(unresolved: -1), throwsAssertionError);
    });
  });
}
