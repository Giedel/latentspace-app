import 'dart:async';

import 'budget/inference_budget_policy.dart';
import 'budget/inference_input_budget.dart';
import 'inference_failure.dart';
import 'interfaces/inference_engine.dart';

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
    _ensureNotDisposed();
    if (!_isModelLoaded) {
      throw const InferenceFailureException(
        InferenceFailureKind.modelUnavailable,
      );
    }
    final trimmed = prompt.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(prompt, 'prompt', 'Prompt must not be empty');
    }

    final budgetFailure = inputBudget.validatePrompt(prompt);
    if (budgetFailure != null) {
      throw InferenceFailureException(
        InferenceFailureKind.contextLimit,
        cause: budgetFailure,
      );
    }

    final request = _GenerationRequest(operation, prompt);
    _queue.add(request);
    _pump();

    await request.ready.future;
    if (request.cancelled) {
      _release(request);
      throw const InferenceCancelledException();
    }

    try {
      await for (final token in _engine.generate(request.prompt)) {
        if (request.cancelled) throw const InferenceCancelledException();
        yield token;
      }
      if (request.cancelled) throw const InferenceCancelledException();
    } catch (error) {
      if (request.cancelled && error is! InferenceCancelledException) {
        throw const InferenceCancelledException();
      }
      rethrow;
    } finally {
      _release(request);
    }
  }

  /// Cancels only the generation owned by [operation].
  ///
  /// Returns true when an active or queued request was cancelled.
  Future<bool> cancel(InferenceOperation operation) async {
    final active = _active;
    if (active != null && active.operation.id == operation.id) {
      active.cancelled = true;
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
      active.cancelled = true;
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
  _GenerationRequest(this.operation, this.prompt);

  final InferenceOperation operation;
  final String prompt;
  final Completer<void> ready = Completer<void>();
  bool cancelled = false;
}
