import 'dart:async';

import '../runtime/inference_coordinator.dart';
import '../runtime/inference_failure.dart';
import '../runtime/interfaces/inference_engine.dart';
import 'agent_prompt_builder.dart';
import 'agent_response.dart';
import 'cancellation_manager.dart';
import 'gateway/action_session.dart';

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

  Future<AgentModelResponse> nextAction(
    ActionSession actions,
    InferenceOperation operation, {
    AgentStepObservation? previous,
  }) => actions.next(
    (request, onEvent) => _generate(
      operation,
      () => _inference.generateTurn(operation: operation, request: request),
      onEvent,
    ),
    previous: previous,
  );

  Future<String> generateText(String taskId, String prompt) async {
    final buffer = StringBuffer();
    final operation = InferenceOperation(
      id: taskId,
      kind: InferenceOperationKind.agentTask,
    );
    await _generate(
      operation,
      () => _inference.generate(operation: operation, prompt: prompt),
      buffer.write,
    );
    return buffer.toString();
  }

  /// Runs one generation with the task's timeout and cancellation.
  Future<void> _generate<T>(
    InferenceOperation operation,
    Stream<T> Function() start,
    void Function(T event) onEvent,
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
