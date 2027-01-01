import 'dart:convert';

import 'package:latentspace/core/ai/runtime/interfaces/inference_engine.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_turn.dart';

/// Passes everything on to the real engine and keeps what the model said, so a
/// wrong result can be explained afterwards.
class RecordingEngine implements StructuredInferenceEngine {
  RecordingEngine(this._engine);

  final InferenceEngine _engine;
  final List<String> _turns = [];

  /// The model's turns since the last call.
  List<String> takeTurns() {
    final turns = [..._turns];
    _turns.clear();
    return turns;
  }

  @override
  Stream<InferenceTurnEvent> generateTurn(InferenceTurnRequest request) async* {
    final watch = Stopwatch()..start();
    final said = StringBuffer();
    if (request.messages.last case InferenceUserMessage(isFromApp: true)) {
      said.write('(second turn) ');
    }
    try {
      await for (final event
          in (_engine as StructuredInferenceEngine).generateTurn(request)) {
        switch (event) {
          case InferenceTextDelta(:final text):
            said.write(text);
          case InferenceToolCallsRequested(:final calls):
            for (final call in calls) {
              said.write(' [${call.name} ${jsonEncode(call.arguments)}]');
            }
        }
        yield event;
      }
    } finally {
      _turns.add('${watch.elapsedMilliseconds} ms: $said');
    }
  }

  @override
  Future<void> prepareTurn(InferenceTurnPreface preface) =>
      (_engine as StructuredInferenceEngine).prepareTurn(preface);

  @override
  Future<void> loadModel(String modelPath) => _engine.loadModel(modelPath);

  @override
  Stream<String> generate(String prompt) => _engine.generate(prompt);

  @override
  Future<void> cancel() => _engine.cancel();

  @override
  Future<void> dispose() => _engine.dispose();
}
