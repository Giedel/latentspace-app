import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/cancellation_manager.dart';

void main() {
  group('CancellationManager', () {
    test('begin initializes fresh state and token', () {
      final manager = CancellationManager();
      expect(manager.isRequested, isFalse);
      expect(manager.isTokenCancelled, isFalse);
      expect(manager.activeCancellation, isNull);

      manager.begin();
      expect(manager.isRequested, isFalse);
      expect(manager.isTokenCancelled, isFalse);
      expect(manager.activeCancellation, isNotNull);
    });

    test('begin disposes previous token before creating a new one', () {
      final manager = CancellationManager();
      manager.begin();
      final firstToken = manager.activeCancellation!;

      manager.begin();
      expect(firstToken.isDisposed, isTrue);
      expect(manager.activeCancellation, isNot(same(firstToken)));
      expect(manager.isRequested, isFalse);
    });

    test('cancel is idempotent and cancels active token', () {
      final manager = CancellationManager();
      manager.begin();

      manager.cancel();
      manager.cancel();

      expect(manager.isRequested, isTrue);
      expect(manager.isTokenCancelled, isTrue);
      expect(manager.throwIfCancelled, throwsA(isA<TaskCancelledSignal>()));
    });

    test('raceWithCancel returns value when operation wins', () async {
      final manager = CancellationManager()..begin();

      final result = await manager.raceWithCancel(Future.value(42));
      expect(result, 42);
    });

    test(
      'raceWithCancel rethrows operation error when operation fails',
      () async {
        final manager = CancellationManager()..begin();

        await expectLater(
          manager.raceWithCancel<int>(Future.error(StateError('boom'))),
          throwsA(isA<StateError>()),
        );
      },
    );

    test(
      'raceWithCancel throws immediately if cancel was called first',
      () async {
        final manager = CancellationManager()..begin();
        final neverCompletes = Completer<int>().future;

        manager.cancel();

        await expectLater(
          manager
              .raceWithCancel(neverCompletes)
              .timeout(const Duration(milliseconds: 200)),
          throwsA(isA<TaskCancelledSignal>()),
        );
      },
    );

    test('raceWithCancel observes losing future error after cancel wins', () async {
      final manager = CancellationManager()..begin();
      final completer = Completer<int>();

      final raceFuture = manager.raceWithCancel(completer.future);
      manager.cancel();

      await expectLater(raceFuture, throwsA(isA<TaskCancelledSignal>()));
      // Completing with error after cancel must not trigger an unhandled error.
      completer.completeError(StateError('late error'));
      await Future<void>.delayed(Duration.zero);
    });

    test('reset clears state and disposes token', () {
      final manager = CancellationManager()..begin();
      final token = manager.activeCancellation!;
      manager.cancel();

      manager.reset();

      expect(manager.isRequested, isFalse);
      expect(manager.isTokenCancelled, isFalse);
      expect(manager.activeCancellation, isNull);
      expect(token.isDisposed, isTrue);
    });
  });
}
