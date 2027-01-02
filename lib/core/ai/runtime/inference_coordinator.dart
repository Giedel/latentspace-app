import 'dart:async';

import 'budget/inference_budget_policy.dart';
import 'budget/inference_input_budget.dart';
import 'budget/inference_turn_budget.dart';
import 'inference_failure.dart';
import 'interfaces/inference_engine.dart';
import 'interfaces/inference_turn.dart';

/// Application-level owner of the shared inference runtime.
///
/// Chat and Agent Tasks share this coordinator.
/// The coordinator serializes access so only one generation uses the runtime
/// at a time, and cancellation is scoped to the owning operation.
class InferenceCoordinator {
  InferenceCoordinator(
    this._engine, {
    InferenceInputBudget? inputBudget,
    InferenceBudgetPolicy? budgetPolicy,
  }) : inputBudget =
           inputBudget ??
           InferenceInputBudget(
             policy: budgetPolicy ?? InferenceBudgetPolicy(),
           );

  final InferenceEngine _engine;

  /// Shared pre-dispatch prompt budget guard. The guard is model-independent
  /// and conservative; it never sends an estimated-oversize prompt to the
  /// native engine.
  final InferenceInputBudget inputBudget;
  final List<_GenerationRequest> _queue = [];
  _GenerationRequest? _active;
  bool _isModelLoaded = false;
  String? _loadedModelPath;
  bool _disposed = false;

  bool get isGenerating => _active != null;

  String? get activeOwnerId => _active?.operation.id;

  bool get isModelLoaded => _isModelLoaded;

  String? get loadedModelPath => _loadedModelPath;

  List<String> get queuedOwnerIds =>
      List.unmodifiable(_queue.map((request) => request.operation.id));

  Future<void> loadModel(String modelPath) async {
    _ensureNotDisposed();
    if (_active != null || _queue.isNotEmpty) {
      throw const InferenceCoordinatorBusyException(
        'Cannot load a model while generation is active or queued.',
      );
    }
    final normalized = modelPath.trim();
    if (normalized.isEmpty) {
      throw ArgumentError.value(
        modelPath,
        'modelPath',
        'Path must not be empty',
      );
    }
    if (_isModelLoaded && _loadedModelPath == normalized) return;
    await _engine.loadModel(normalized);
    _isModelLoaded = true;
    _loadedModelPath = normalized;
  }

  Future<void> unloadModel() async {
    _ensureNotDisposed();
    if (_active != null || _queue.isNotEmpty) {
      throw const InferenceCoordinatorBusyException(
        'Cannot unload the model while generation is active or queued.',
      );
    }
    await _engine.dispose();
    _isModelLoaded = false;
    _loadedModelPath = null;
  }

  /// Streams a generation owned by [operation].
  ///
  /// Requests are served first-in, first-out. A queued request starts only
  /// after the preceding generation releases the runtime.
  /// Throws [InferenceCancelledException] when [operation] is cancelled.
  Stream<String> generate({
    required InferenceOperation operation,
    required String prompt,
  }) async* {
    _ensureReady();
    final trimmed = prompt.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(prompt, 'prompt', 'Prompt must not be empty');
    }

    _throwIfOverBudget(inputBudget.validatePrompt(prompt));
    yield* _runExclusive(operation, () => _engine.generate(prompt));
  }

  /// Streams one structured model step owned by [operation].
  ///
  /// Shares the queue, budget guard, and cancellation of [generate]. Tool calls
  /// are only reported; the caller validates, authorizes, and runs them.
  Stream<InferenceTurnEvent> generateTurn({
    required InferenceOperation operation,
    required InferenceTurnRequest request,
  }) async* {
    _ensureReady();
    final engine = _structuredEngine;
    _throwIfOverBudget(
      inputBudget.validateTurn(request, heldTokens: _heldTokens(request)),
    );
    yield* _runExclusive(operation, () => engine.generateTurn(request));
  }

  /// The size of [request] in tokens: counted by the engine as far as it holds
  /// the conversation, and estimated for the rest.
  int estimateTurn(InferenceTurnRequest request) =>
      inputBudget.estimateTurn(request, heldTokens: _heldTokens(request));

  int? _heldTokens(InferenceTurnRequest request) => switch (_engine) {
    final CountsTokens engine => engine.heldTokens(request.preface),
    _ => null,
  };

  /// Processes [preface] ahead of the turn that will use it.
  ///
  /// Waits its turn like a generation. Once running it cannot be interrupted.
  Future<void> prepareTurn({
    required InferenceOperation operation,
    required InferenceTurnPreface preface,
  }) async {
    _ensureReady();
    final engine = _structuredEngine;
    _throwIfOverBudget(inputBudget.validatePreface(preface));
    await _runExclusive(
      operation,
      () => Stream.fromFuture(engine.prepareTurn(preface)),
    ).drain<void>();
  }

  StructuredInferenceEngine get _structuredEngine {
    final engine = _engine;
    if (engine is StructuredInferenceEngine) return engine;
    throw const InferenceEngineException(
      code: 'UNSUPPORTED',
      message: 'The active engine does not support structured turns',
    );
  }

  Stream<T> _runExclusive<T>(
    InferenceOperation operation,
    Stream<T> Function() start,
  ) async* {
    final request = _GenerationRequest(operation);
    _queue.add(request);
    _pump();

    await request.ready.future;
    if (request.cancelled) {
      _release(request);
      throw const InferenceCancelledException();
    }

    final StreamIterator<T> source;
    try {
      source = StreamIterator(start());
    } catch (_) {
      _release(request);
      rethrow;
    }
    var next = source.moveNext();
    try {
      while (await Future.any([next, request.whenCancelled])) {
        if (request.cancelled) break;
        yield source.current;
        if (request.cancelled) break;
        next = source.moveNext();
      }
      if (request.cancelled) throw const InferenceCancelledException();
    } catch (error) {
      if (request.cancelled && error is! InferenceCancelledException) {
        throw const InferenceCancelledException();
      }
      rethrow;
    } finally {
      if (request.cancelled) {
        unawaited(_releaseWhenStopped(request, source, next));
      } else {
        await source.cancel();
        _release(request);
      }
    }
  }

  /// Keeps the runtime reserved until a cancelled engine call responds, which
  /// can take many seconds, while its owner is already done.
  Future<void> _releaseWhenStopped<T>(
    _GenerationRequest request,
    StreamIterator<T> source,
    Future<bool> next,
  ) async {
    try {
      await next;
      await source.cancel();
    } catch (_) {
      // The owner was already told that the request was cancelled.
    } finally {
      _release(request);
    }
  }

  /// Cancels only the generation owned by [operation].
  ///
  /// The owner's stream ends at once. The next request still waits until the
  /// engine has stopped. Returns true when an active or queued request was
  /// cancelled.
  Future<bool> cancel(InferenceOperation operation) async {
    final active = _active;
    if (active != null && active.operation.id == operation.id) {
      active.cancel();
      await _engine.cancel();
      return true;
    }

    final index = _queue.indexWhere(
      (request) => request.operation.id == operation.id,
    );
    if (index == -1) return false;
    final queued = _queue.removeAt(index);
    queued.cancelled = true;
    queued.ready.complete();
    return true;
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final request in _queue) {
      request.cancelled = true;
      request.ready.complete();
    }
    _queue.clear();
    final active = _active;
    if (active != null) {
      active.cancel();
      try {
        await _engine.cancel();
      } catch (_) {
        // Disposal must still release native resources.
      }
    }
    await _engine.dispose();
    _isModelLoaded = false;
    _loadedModelPath = null;
  }

  void _pump() {
    while (_active == null && _queue.isNotEmpty) {
      final request = _queue.removeAt(0);
      if (request.cancelled) {
        request.ready.complete();
        continue;
      }
      _active = request;
      request.ready.complete();
    }
  }

  void _release(_GenerationRequest request) {
    if (!identical(_active, request)) return;
    _active = null;
    _pump();
  }

  void _ensureReady() {
    _ensureNotDisposed();
    if (!_isModelLoaded) {
      throw const InferenceFailureException(
        InferenceFailureKind.modelUnavailable,
      );
    }
  }

  void _throwIfOverBudget(InferenceBudgetFailure? failure) {
    if (failure == null) return;
    throw InferenceFailureException(
      InferenceFailureKind.contextLimit,
      cause: failure,
    );
  }

  void _ensureNotDisposed() {
    if (_disposed) {
      throw const InferenceCoordinatorBusyException(
        'Inference coordinator has been disposed.',
      );
    }
  }
}

/// Identifies the owner of one shared inference operation.
class InferenceOperation {
  const InferenceOperation({required this.id, required this.kind});

  final String id;
  final InferenceOperationKind kind;
}

enum InferenceOperationKind { chat, agentTask }

/// Thrown when model lifecycle work conflicts with active generation.
class InferenceCoordinatorBusyException implements Exception {
  const InferenceCoordinatorBusyException(this.message);

  final String message;

  @override
  String toString() => 'InferenceCoordinatorBusyException: $message';
}

/// Thrown when the owner explicitly cancels a queued or active generation.
class InferenceCancelledException implements Exception {
  const InferenceCancelledException();

  @override
  String toString() => 'InferenceCancelledException';
}

class _GenerationRequest {
  _GenerationRequest(this.operation);

  final InferenceOperation operation;
  final Completer<void> ready = Completer<void>();
  final Completer<bool> _cancellation = Completer<bool>();
  bool cancelled = false;

  /// Completes with false when an active request is cancelled.
  Future<bool> get whenCancelled => _cancellation.future;

  void cancel() {
    cancelled = true;
    if (!_cancellation.isCompleted) _cancellation.complete(false);
  }
}
