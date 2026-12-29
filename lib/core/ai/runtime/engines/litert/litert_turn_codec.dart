import 'dart:convert';

import '../../interfaces/inference_engine.dart';
import '../../interfaces/inference_turn.dart';

/// Converts structured turns to and from the native channel format.
///
/// Kotlin counterpart: `StructuredTurnMapper.kt`.
abstract final class LiteRtTurnCodec {
  /// [continues] names the open conversation this turn may continue. The full
  /// request is still sent, in case the native side no longer has it.
  static Map<String, Object?> encodeRequest(
    InferenceTurnRequest request, {
    required int turnId,
    int? continues,
  }) {
    return {
      ...encodePreface(request.preface, turnId: turnId, continues: continues),
      'message': _message(request.messages.last),
    };
  }

  static Map<String, Object?> encodePreface(
    InferenceTurnPreface preface, {
    required int turnId,
    int? continues,
  }) {
    return {
      'turnId': turnId,
      'continues': continues,
      'systemInstruction': preface.systemInstruction,
      'history': [for (final message in preface.history) _message(message)],
      'tools': [for (final tool in preface.tools) jsonEncode(tool.toJson())],
    };
  }

  /// Equal for prefaces the model would read identically.
  static String prefaceKey(InferenceTurnPreface preface) =>
      jsonEncode(encodePreface(preface, turnId: 0));

  /// Decodes a text or tool-call event.
  static InferenceTurnEvent decodeEvent(Map<Object?, Object?> event) {
    final text = event['text'];
    if (text is String) return InferenceTextDelta(text);
    final calls = event['toolCalls'];
    if (calls is List) {
      return InferenceToolCallsRequested([
        for (final call in calls) _toolCall(call),
      ]);
    }
    throw const InferenceEngineException(
      code: 'INVALID_EVENT',
      message: 'Unrecognized structured turn event',
    );
  }

  static Map<String, Object?> _message(InferenceMessage message) {
    return switch (message) {
      InferenceUserMessage(:final text) => {'role': 'user', 'text': text},
      InferenceModelMessage(:final text, :final toolCalls) => {
        'role': 'model',
        'text': text,
        'toolCalls': [
          for (final call in toolCalls)
            {'name': call.name, 'arguments': call.arguments},
        ],
      },
      InferenceToolResultsMessage(:final results) => {
        'role': 'tool',
        'results': [
          for (final result in results)
            {'name': result.name, 'response': jsonEncode(result.response)},
        ],
      },
    };
  }

  static InferenceToolCall _toolCall(Object? raw) {
    if (raw case {
      'name': final String name,
      'arguments': final Map arguments,
    }) {
      return InferenceToolCall(
        name: name,
        arguments: _jsonValue(arguments)! as Map<String, Object?>,
      );
    }
    throw const InferenceEngineException(
      code: 'INVALID_EVENT',
      message: 'Malformed native tool call',
    );
  }

  /// The channel returns `Map<Object?, Object?>`; tools expect string keys.
  static Object? _jsonValue(Object? value) {
    return switch (value) {
      Map() => <String, Object?>{
        for (final entry in value.entries)
          entry.key.toString(): _jsonValue(entry.value),
      },
      List() => <Object?>[for (final item in value) _jsonValue(item)],
      _ => value,
    };
  }
}
