/// Abstract interface for the LatentSpace on-device inference engine.
///
/// Every concrete engine implementation (LiteRT-LM, llama.cpp, etc.) must
/// satisfy this contract. The rest of the application depends only on this
/// interface, keeping the runtime layer interchangeable.
abstract class InferenceEngine {
  /// Loads a model from [modelPath] into the engine.
  ///
  /// [modelPath] must point to a valid model file inside the app's internal
  /// storage. The file must be placed there manually (via adb push or
  /// sideloading) before calling this method.
  ///
  /// Throws an [InferenceEngineException] on failure.
  Future<void> loadModel(String modelPath);

  /// Starts an asynchronous generation pass for [prompt].
  ///
  /// Returns a [Stream] of token strings. The stream emits one event per
  /// received token and closes naturally when generation finishes.
  ///
  /// Throws an [InferenceEngineException] if no model is loaded.
  Stream<String> generate(String prompt);

  /// Requests cancellation of the current generation.
  ///
  /// The in-progress generation will stop at the next safe point. The
  /// returned [Future] completes when the cancellation request has been
  /// delivered to the native layer.
  Future<void> cancel();

  /// Closes the engine and releases all native resources.
  ///
  /// After calling this method the engine instance must not be used again.
  Future<void> dispose();
}

/// Exception thrown by [InferenceEngine] when a native operation fails.
class InferenceEngineException implements Exception {
  /// Machine-readable error code (e.g. "MODEL_NOT_LOADED").
  final String code;

  /// Human-readable description of the failure.
  final String message;

  /// Optional additional diagnostic detail from the native layer.
  final String? details;

  const InferenceEngineException({
    required this.code,
    required this.message,
    this.details,
  });

  @override
  String toString() =>
      'InferenceEngineException($code): $message'
      '${details != null ? ' — $details' : ''}';
}
