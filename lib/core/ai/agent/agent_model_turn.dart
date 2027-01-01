import 'dart:async';

import '../runtime/inference_coordinator.dart';
import '../runtime/inference_failure.dart';
import '../runtime/interfaces/inference_engine.dart';
import '../runtime/interfaces/inference_turn.dart';
import 'cancellation_manager.dart';

/// Runs the model for one agent task, one generation at a time, with the
/// task's timeout and cancellation.
class AgentModelTurn {
  AgentModelTurn({
    required this._inference,
    required this._cancellation,
    required this._timeout,
  });

  final InferenceCoordinator _inference;
  final CancellationManager _cancellation;
  final Duration? _timeout;
  InferenceOperation? _operation;

  /// Stops the generation that is running, if any.
  Future<void> cancel() async {
    final operation = _operation;
    if (operation != null) await _inference.cancel(operation);
  }

  /// Returns what the model wrote and called. [onText] receives the text so
  /// far, each time it grows.
  Future<InferenceModelMessage> run(
    InferenceOperation operation,
    InferenceTurnRequest request, {
    required void Function(String text) onText,
  }) async {
    final text = StringBuffer();
    final calls = <InferenceToolCall>[];
    await _generate(
      operation,
      () => _inference.generateTurn(operation: operation, request: request),
      (event) {
        switch (event) {
          case InferenceTextDelta(text: final delta):
            // What follows a call was written without knowing its result.
            if (calls.isNotEmpty) return;
            text.write(delta);
            onText('$text');
          case InferenceToolCallsRequested(calls: final requested):
            calls.addAll(requested);
        }
      },
    );
    return InferenceModelMessage(text: '$text', toolCalls: calls);
  }

  /// Runs one generation with the task's timeout and cancellation.
  Future<void> _generate(
    InferenceOperation operation,
    Stream<InferenceTurnEvent> Function() start,
    void Function(InferenceTurnEvent event) onEvent,
  ) async {
    _cancellation.throwIfCancelled();
    _operation = operation;
    final timeout = _timeout;
    var timedOut = false;
    Timer? timer;
    try {
      if (timeout != null) {
        timer = Timer(timeout, () {
          timedOut = true;
          unawaited(_inference.cancel(operation));
        });
      }
      await for (final event in start()) {
        if (timedOut) {
          throw const InferenceFailureException(InferenceFailureKind.timeout);
        }
        if (_cancellation.isRequested) {
          throw const TaskCancelledSignal();
        }
        onEvent(event);
      }
      if (timedOut) {
        throw const InferenceFailureException(InferenceFailureKind.timeout);
      }
    } on InferenceCancelledException {
      if (timedOut) {
        throw const InferenceFailureException(InferenceFailureKind.timeout);
      }
      if (_cancellation.isRequested) {
        throw const TaskCancelledSignal();
      }
      rethrow;
    } on InferenceFailureException {
      rethrow;
    } on InferenceEngineException catch (error) {
      if (timedOut) {
        throw InferenceFailureException(
          InferenceFailureKind.timeout,
          cause: error,
        );
      }
      if (_cancellation.isRequested) {
        throw const TaskCancelledSignal();
      }
      throw InferenceFailureException(
        classifyInferenceFailure(error),
        cause: error,
      );
    } on InferenceCoordinatorBusyException catch (error) {
      throw InferenceFailureException(
        classifyInferenceFailure(error),
        cause: error,
      );
    } finally {
      timer?.cancel();
      _operation = null;
    }
  }
}
