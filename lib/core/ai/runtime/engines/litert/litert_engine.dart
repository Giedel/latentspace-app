import 'dart:async';

import 'package:flutter/services.dart';

import '../../interfaces/inference_engine.dart';
import '../../interfaces/inference_turn.dart';
import 'litert_turn_codec.dart';

/// LiteRT-LM implementation of [InferenceEngine].
///
/// Communicates with the native Kotlin [InferenceChannelHandler] via
/// Android Platform Channels:
///
///   MethodChannel  "com.latentspace/inference"    → loadModel, generate, generateTurn, prepareTurn, cancel, closeEngine
///   EventChannel   "com.latentspace/token_stream" → streaming token events from native
///
/// Model installation and integrity are owned by `ModelLifecycleManager`;
/// this engine receives only a verified path from `InferenceCoordinator`.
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
class LiteRtEngine implements StructuredInferenceEngine, CountsTokens {
  static const _methodChannel = MethodChannel('com.latentspace/inference');
  static const _eventChannel = EventChannel('com.latentspace/token_stream');

  /// End-of-stream sentinel emitted by the native handler when generation
  /// completes. The [generate] stream closes on receiving this value.
  static const _endOfStreamSentinel = 'endOfStream';

  static int _nextTurnId = 1;

  /// The conversation the native side was last known to hold open, and what it
  /// contains. Only a hint: the native side checks the id and rebuilds the
  /// conversation when it no longer has it.
  ///
  /// `tokens` is its real size, or null when it was not counted.
  ({int id, String prefaceKey, int? tokens})? _open;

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
      await _methodChannel.invokeMethod<void>('loadModel', {
        'modelPath': modelPath,
      });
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
  Stream<String> generate(String prompt) {
    return _receive<String>(
      method: 'generate',
      arguments: {'prompt': prompt},
      onEvent: (event, output) {
        if (event is! String) return;
        if (event == _endOfStreamSentinel) {
          output.close();
        } else {
          output.add(event);
        }
      },
    );
  }

  /// Runs one structured turn with native tool calling.
  ///
  /// Events carry the turn id, so late events from a cancelled turn cannot
  /// leak into the next one.
  @override
  Stream<InferenceTurnEvent> generateTurn(InferenceTurnRequest request) {
    final turnId = _nextTurnId++;
    final text = StringBuffer();
    final calls = <InferenceToolCall>[];
    return _receive<InferenceTurnEvent>(
      method: 'generateTurn',
      arguments: LiteRtTurnCodec.encodeRequest(
        request,
        turnId: turnId,
        continues: _continues(LiteRtTurnCodec.prefaceKey(request.preface)),
      ),
      onEvent: (event, output) {
        if (event is! Map || event['turnId'] != turnId) return;
        if (event['done'] == true) {
          _open = (
            id: turnId,
            prefaceKey: LiteRtTurnCodec.prefaceKey(
              InferenceTurnPreface(
                systemInstruction: request.systemInstruction,
                history: [
                  ...request.messages,
                  InferenceModelMessage(text: '$text', toolCalls: calls),
                ],
                tools: request.tools,
              ),
            ),
            tokens: switch (event['tokens']) {
              final int tokens when tokens > 0 => tokens,
              _ => null,
            },
          );
          output.close();
          return;
        }
        final decoded = LiteRtTurnCodec.decodeEvent(event);
        switch (decoded) {
          case InferenceTextDelta(text: final delta):
            text.write(delta);
          case InferenceToolCallsRequested(calls: final requested):
            calls.addAll(requested);
        }
        output.add(decoded);
      },
    );
  }

  @override
  Future<void> prepareTurn(InferenceTurnPreface preface) async {
    final turnId = _nextTurnId++;
    final key = LiteRtTurnCodec.prefaceKey(preface);
    try {
      await _methodChannel.invokeMethod<void>(
        'prepareTurn',
        LiteRtTurnCodec.encodePreface(
          preface,
          turnId: turnId,
          continues: _continues(key),
        ),
      );
    } on PlatformException catch (e) {
      throw InferenceEngineException(
        code: e.code,
        message: e.message ?? 'prepareTurn failed',
        details: e.details?.toString(),
      );
    }
    _open = (id: turnId, prefaceKey: key, tokens: null);
  }

  @override
  int? heldTokens(InferenceTurnPreface preface) {
    final open = _open;
    return open?.tokens != null &&
            open!.prefaceKey == LiteRtTurnCodec.prefaceKey(preface)
        ? open.tokens
        : null;
  }

  int? _continues(String prefaceKey) {
    final open = _open;
    return open?.prefaceKey == prefaceKey ? open?.id : null;
  }

  /// Listens to native events before invoking [method], so events sent right
  /// after the native side starts are not lost.
  Stream<T> _receive<T>({
    required String method,
    required Map<String, Object?> arguments,
    required void Function(Object? event, StreamController<T> output) onEvent,
  }) {
    late final StreamController<T> output;
    StreamSubscription<Object?>? events;

    void fail(Object error, [StackTrace? stackTrace]) {
      if (output.isClosed) return;
      output.addError(
        error is PlatformException
            ? InferenceEngineException(
                code: error.code,
                message: error.message ?? '$method failed',
                details: error.details?.toString(),
              )
            : error,
        stackTrace,
      );
      output.close();
    }

    output = StreamController<T>(
      onListen: () async {
        events = _eventChannel.receiveBroadcastStream().listen(
          (event) {
            if (output.isClosed) return;
            try {
              onEvent(event, output);
            } on InferenceEngineException catch (error, stackTrace) {
              fail(error, stackTrace);
            }
          },
          onError: (Object error, StackTrace stackTrace) {
            // A late error from a turn that was already stopped.
            if (error is PlatformException &&
                error.details is int &&
                error.details != arguments['turnId']) {
              return;
            }
            fail(error, stackTrace);
          },
          onDone: output.close,
        );
        try {
          await _methodChannel.invokeMethod<void>(method, arguments);
        } on PlatformException catch (error, stackTrace) {
          fail(error, stackTrace);
        }
      },
      onPause: () => events?.pause(),
      onResume: () => events?.resume(),
      onCancel: () => events?.cancel(),
    );
    return output.stream;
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
