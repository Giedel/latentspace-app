import 'dart:async';

import 'package:flutter/services.dart' show PlatformException;

import 'inference_coordinator.dart';
import 'interfaces/inference_engine.dart';

/// Categories of local inference failures that the UI and agent loop handle
/// with actionable, content-free user messages.
enum InferenceFailureKind {
  modelUnavailable,
  modelBusyOrSwitching,
  timeout,
  contextLimit,
  invalidOutput,
  interruptedStream,
  unknown,
}

/// Typed wrapper raised when a local inference call fails in a known way.
class InferenceFailureException implements Exception {
  const InferenceFailureException(this.kind, {this.cause});

  final InferenceFailureKind kind;
  final Object? cause;

  String get userMessage => inferenceFailureMessage(kind);

  @override
  String toString() => 'InferenceFailureException(${kind.name}): $userMessage';
}

/// Classifies a local runtime failure without exposing raw internal details.
InferenceFailureKind classifyInferenceFailure(Object error) {
  if (error is InferenceFailureException) return error.kind;
  if (error is InferenceCoordinatorBusyException) {
    return InferenceFailureKind.modelBusyOrSwitching;
  }
  if (error is TimeoutException) return InferenceFailureKind.timeout;

  if (error is PlatformException) {
    if (_looksLikeTokenOverflow('${error.code} ${error.message ?? ''}')) {
      return InferenceFailureKind.contextLimit;
    }
  }

  if (error is InferenceEngineException) {
    final code = error.code.toUpperCase();
    final message = error.message.toLowerCase();
    if (code.contains('NOT_LOADED') ||
        code.contains('UNAVAILABLE') ||
        code.contains('MODEL_MISSING') ||
        message.contains('not loaded')) {
      return InferenceFailureKind.modelUnavailable;
    }
    if (code.contains('BUSY') || code.contains('SWITCH')) {
      return InferenceFailureKind.modelBusyOrSwitching;
    }
    if (code.contains('TIMEOUT') || message.contains('timed out')) {
      return InferenceFailureKind.timeout;
    }
    if (code.contains('CONTEXT') ||
        code.contains('TOO_LONG') ||
        code.contains('TOKEN_LIMIT') ||
        _looksLikeTokenOverflow('${error.code} ${error.message}')) {
      return InferenceFailureKind.contextLimit;
    }
    if (code.contains('INTERRUPT') ||
        code.contains('ABORT') ||
        code.contains('STREAM')) {
      return InferenceFailureKind.interruptedStream;
    }
  }

  if (error is FormatException) return InferenceFailureKind.invalidOutput;
  return InferenceFailureKind.unknown;
}

/// Recognizes observed native token-overflow wording without exposing raw
/// engine details to the user.
bool _looksLikeTokenOverflow(String raw) {
  final text = raw.toLowerCase();
  return text.contains('input token ids are too long') ||
      text.contains('exceeding the maximum number of tokens') ||
      text.contains('maximum number of tokens') ||
      text.contains('too many tokens') ||
      text.contains('token limit') ||
      text.contains('context length') ||
      text.contains('context limit') ||
      text.contains('prompt is too long') ||
      text.contains('input is too long') ||
      (text.contains('generate_failed') &&
          (text.contains('token') ||
              text.contains('too long') ||
              text.contains('exceed')));
}

/// Safe, actionable user-facing message for each [InferenceFailureKind].
String inferenceFailureMessage(InferenceFailureKind kind) {
  return switch (kind) {
    InferenceFailureKind.modelUnavailable =>
      'The selected model is not ready. Please load a model and try again.',
    InferenceFailureKind.modelBusyOrSwitching =>
      'The model is currently busy. Please try again shortly.',
    InferenceFailureKind.timeout =>
      'Generation timed out before finishing. Please try again.',
    InferenceFailureKind.contextLimit => 'This task contains too much information. Please shorten it and try again.',
    InferenceFailureKind.invalidOutput =>
      'The model returned an unreadable response. Please try again.',
    InferenceFailureKind.interruptedStream =>
      'Generation was interrupted before finishing. Please try again.',
    InferenceFailureKind.unknown =>
      'The model encountered an error. Please try again.',
  };
}
