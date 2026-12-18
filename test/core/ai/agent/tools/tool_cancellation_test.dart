import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/tool_cancellation.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';

void main() {
  group('ToolCancellation', () {
    test('starts neither cancelled nor disposed', () {
      final token = ToolCancellation();

      expect(token.isCancelled, isFalse);
      expect(token.isDisposed, isFalse);
    });

    test('whenCancelled completes only after cancel', () async {
      final token = ToolCancellation();
      var cancelled = false;
      unawaited(token.whenCancelled.then((_) => cancelled = true));

      await pumpEventQueue();
      expect(cancelled, isFalse);

      token.cancel();
      await pumpEventQueue();
      expect(cancelled, isTrue);
    });

    test('dispose does not complete whenCancelled', () async {
      final token = ToolCancellation();
      var cancelled = false;
      unawaited(token.whenCancelled.then((_) => cancelled = true));

      token.dispose();
      await pumpEventQueue();

      expect(cancelled, isFalse);
      expect(token.isCancelled, isFalse);
      expect(token.isDisposed, isTrue);
    });

    test('whenDisposed completes only after dispose', () async {
      final token = ToolCancellation();
      var disposed = false;
      unawaited(token.whenDisposed.then((_) => disposed = true));

      await pumpEventQueue();
      expect(disposed, isFalse);

      token.dispose();
      await pumpEventQueue();
      expect(disposed, isTrue);
    });

    test('cancel is idempotent', () async {
      final token = ToolCancellation();
      var completions = 0;
      unawaited(token.whenCancelled.then((_) => completions++));

      token.cancel();
      token.cancel();
      await pumpEventQueue();

      expect(completions, 1);
      expect(token.isCancelled, isTrue);
    });

    test('dispose is idempotent', () async {
      final token = ToolCancellation();
      var completions = 0;
      unawaited(token.whenDisposed.then((_) => completions++));

      token.dispose();
      token.dispose();
      await pumpEventQueue();

      expect(completions, 1);
      expect(token.isDisposed, isTrue);
    });

    test('cancel after dispose is a no-op', () async {
      final token = ToolCancellation();
      var cancelled = false;
      unawaited(token.whenCancelled.then((_) => cancelled = true));

      token.dispose();
      token.cancel();
      await pumpEventQueue();

      expect(token.isCancelled, isFalse);
      expect(cancelled, isFalse);
    });

    test('cancellation stays visible after dispose', () async {
      final token = ToolCancellation();

      token.cancel();
      token.dispose();

      expect(token.isCancelled, isTrue);
      expect(token.isDisposed, isTrue);
    });

    test('throwIfCancelled checks cancellation only', () {
      final active = ToolCancellation();
      expect(active.throwIfCancelled, returnsNormally);

      final disposed = ToolCancellation()..dispose();
      expect(disposed.throwIfCancelled, returnsNormally);

      final cancelled = ToolCancellation()..cancel();
      expect(
        cancelled.throwIfCancelled,
        throwsA(isA<ToolCancelledException>()),
      );

      // Cancellation is sticky: it still throws after the token is disposed.
      cancelled.dispose();
      expect(
        cancelled.throwIfCancelled,
        throwsA(isA<ToolCancelledException>()),
      );
    });

    test('throwIfUnavailable rejects cancelled and disposed tokens', () {
      final cancelled = ToolCancellation()..cancel();
      expect(
        cancelled.throwIfUnavailable,
        throwsA(isA<ToolCancelledException>()),
      );

      final disposed = ToolCancellation()..dispose();
      expect(
        disposed.throwIfUnavailable,
        throwsA(isA<ToolExecutionException>()),
      );

      expect(ToolCancellation().throwIfUnavailable, returnsNormally);
    });
  });

  group('ToolContext cancellation', () {
    test('defaults to no cancellation', () {
      const context = ToolContext();

      expect(context.cancellation, isNull);
      expect(context.isCancelled, isFalse);
      expect(context.throwIfCancelled, returnsNormally);
      expect(context.throwIfUnavailable, returnsNormally);
    });

    test('delegates to the provided token', () {
      final token = ToolCancellation();
      final context = ToolContext(cancellation: token);

      expect(context.isCancelled, isFalse);

      token.cancel();

      expect(context.isCancelled, isTrue);
      expect(
        context.throwIfCancelled,
        throwsA(isA<ToolCancelledException>()),
      );
    });
  });
}
