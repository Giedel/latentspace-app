import 'package:flutter/services.dart';

import '../../interfaces/inference_engine.dart';

/// LiteRT-LM implementation of [InferenceEngine].
///
/// Communicates with the native Kotlin [InferenceChannelHandler] via
/// Android Platform Channels:
///
///   MethodChannel  "com.latentspace/inference"    → loadModel, generate, cancel, closeEngine
///   EventChannel   "com.latentspace/token_stream" → streaming token events from native
///
/// ## Model file installation (Debug Build via run-as)
///
/// On non-rooted Android devices, `/data/user/0/` cannot be written directly
/// by standard `adb push` due to Android application sandbox permissions.
///
/// For debug builds, use `run-as` to install the model into the app's internal
/// files directory:
///
/// ```bash
/// # Step 1: Ensure target directory exists inside app sandbox
/// adb exec-out run-as com.example.latentspace mkdir -p files/models/litert
///
/// # Step 2: Stream model file directly into app internal storage
/// adb exec-out run-as com.example.latentspace sh -c 'cat > files/models/litert/gemma-4-E2B-it.litertlm' < gemma-4-E2B-it.litertlm
/// ```
///
/// Alternatively, push to `/data/local/tmp/` and copy via `run-as`:
/// ```bash
/// adb push gemma-4-E2B-it.litertlm /data/local/tmp/
/// adb shell "run-as com.example.latentspace mkdir -p files/models/litert && run-as com.example.latentspace cp /data/local/tmp/gemma-4-E2B-it.litertlm files/models/litert/ && rm /data/local/tmp/gemma-4-E2B-it.litertlm"
/// ```
///
/// ## Stream contract
///
/// [generate] returns a [Stream<String>]. Each emitted string is a partial
/// token from the native layer. The stream closes when the native side
/// sends the sentinel value "endOfStream".
///
/// ## Thread safety
///
/// All blocking work (model loading, inference) runs on a dedicated single-threaded
/// background executor (`litert-runtime-worker`). Flutter method and event channel
/// calls are dispatched on the platform (main) thread automatically by the Flutter engine.
class LiteRtEngine implements InferenceEngine {
  static const _methodChannel = MethodChannel('com.latentspace/inference');
  static const _eventChannel = EventChannel('com.latentspace/token_stream');

  /// End-of-stream sentinel emitted by the native handler when generation
  /// completes. The [generate] stream closes on receiving this value.
  static const _endOfStreamSentinel = 'endOfStream';

  /// Returns the absolute path to the default model directory inside the
  /// app's internal storage (`<context.filesDir>/models/litert`).
  Future<String?> getDefaultModelDir() async {
    try {
      return await _methodChannel.invokeMethod<String>('getDefaultModelDir');
    } on PlatformException catch (e) {
      throw InferenceEngineException(
        code: e.code,
        message: e.message ?? 'getDefaultModelDir failed',
        details: e.details?.toString(),
      );
    }
  }

  // -------------------------------------------------------------------------
  // InferenceEngine interface
  // -------------------------------------------------------------------------

  /// Loads the model at [modelPath] via the native LiteRT-LM engine.
  ///
  /// Throws [InferenceEngineException] if the native call fails (e.g. file not
  /// found, unsupported format, insufficient memory).
  @override
  Future<void> loadModel(String modelPath) async {
    try {
      await _methodChannel.invokeMethod<void>(
        'loadModel',
        {'modelPath': modelPath},
      );
    } on PlatformException catch (e) {
      throw InferenceEngineException(
        code: e.code,
        message: e.message ?? 'loadModel failed',
        details: e.details?.toString(),
      );
    }
  }

  /// Starts generation for [prompt] and returns a stream of token strings.
  ///
  /// The stream closes automatically when generation finishes (the native
  /// side sends the [_endOfStreamSentinel]) or if an error occurs.
  ///
  /// Throws [InferenceEngineException] if the native method call fails
  /// (e.g. no model loaded, generation already in progress).
  @override
  Stream<String> generate(String prompt) async* {
    // Initiate generation. The native side acknowledges immediately and
    // begins streaming tokens via the EventChannel.
    try {
      await _methodChannel.invokeMethod<void>(
        'generate',
        {'prompt': prompt},
      );
    } on PlatformException catch (e) {
      throw InferenceEngineException(
        code: e.code,
        message: e.message ?? 'generate invocation failed',
        details: e.details?.toString(),
      );
    }

    // Receive the token stream from the EventChannel.
    await for (final dynamic event in _eventChannel.receiveBroadcastStream()) {
      if (event is String) {
        if (event == _endOfStreamSentinel) {
          // Native side signals end of generation — close the stream.
          return;
        }
        yield event;
      }
    }
  }

  /// Sends a cancellation request to the native layer.
  ///
  /// The native handler cancels the coroutine Job cooperatively. The
  /// [generate] stream will close shortly after this call returns.
  @override
  Future<void> cancel() async {
    try {
      await _methodChannel.invokeMethod<void>('cancel');
    } on PlatformException catch (e) {
      throw InferenceEngineException(
        code: e.code,
        message: e.message ?? 'cancel failed',
        details: e.details?.toString(),
      );
    }
  }

  /// Closes the native LiteRT-LM engine and releases all resources.
  ///
  /// The native handler waits for any active generation to complete before
  /// unloading the model. After this call the instance must not be reused.
  @override
  Future<void> dispose() async {
    try {
      await _methodChannel.invokeMethod<void>('closeEngine');
    } on PlatformException catch (e) {
      throw InferenceEngineException(
        code: e.code,
        message: e.message ?? 'closeEngine failed',
        details: e.details?.toString(),
      );
    }
  }
}
