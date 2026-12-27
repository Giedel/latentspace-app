import 'dart:async';

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/runtime/inference_coordinator.dart';
import 'package:latentspace/core/ai/runtime/inference_failure.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_engine.dart';

void main() {
  group('classifyInferenceFailure', () {
    test('classifies model unavailable and not loaded errors', () {
      expect(
        classifyInferenceFailure(
          const InferenceEngineException(
            code: 'MODEL_NOT_LOADED',
            message: 'no model',
          ),
        ),
        InferenceFailureKind.modelUnavailable,
      );
      expect(
        inferenceFailureMessage(InferenceFailureKind.modelUnavailable),
        'The selected model is not ready. Please load a model and try again.',
      );
    });

    test('classifies busy and model-switching errors', () {
      expect(
        classifyInferenceFailure(
          const InferenceCoordinatorBusyException('busy'),
        ),
        InferenceFailureKind.modelBusyOrSwitching,
      );
      expect(
        classifyInferenceFailure(
          const InferenceEngineException(code: 'ENGINE_BUSY', message: 'busy'),
        ),
        InferenceFailureKind.modelBusyOrSwitching,
      );
      expect(
        inferenceFailureMessage(InferenceFailureKind.modelBusyOrSwitching),
        'The model is currently busy. Please try again shortly.',
      );
    });

    test('classifies timeout errors', () {
      expect(
        classifyInferenceFailure(TimeoutException('slow')),
        InferenceFailureKind.timeout,
      );
      expect(
        classifyInferenceFailure(
          const InferenceEngineException(
            code: 'GENERATION_TIMEOUT',
            message: 'timed out',
          ),
        ),
        InferenceFailureKind.timeout,
      );
      expect(
        inferenceFailureMessage(InferenceFailureKind.timeout),
        contains('timed out'),
      );
    });

    test('classifies context limit errors', () {
      expect(
        classifyInferenceFailure(
          const InferenceEngineException(
            code: 'CONTEXT_LIMIT',
            message: 'exceeded',
          ),
        ),
        InferenceFailureKind.contextLimit,
      );
      expect(
        inferenceFailureMessage(InferenceFailureKind.contextLimit),
        'This task contains too much information. Please shorten it and try again.',
      );
    });

    test('classifies native token-overflow wording as context limit', () {
      const message =
          'Status Code: 3. Message Input token ids are too long. '
          'Exceeding the maximum number of tokens allowed: 4334>= 4096';
      expect(
        classifyInferenceFailure(
          PlatformException(code: 'GENERATE_FAILED', message: message),
        ),
        InferenceFailureKind.contextLimit,
      );
      expect(
        classifyInferenceFailure(
          const InferenceEngineException(
            code: 'GENERATE_FAILED',
            message: message,
          ),
        ),
        InferenceFailureKind.contextLimit,
      );
      expect(
        classifyInferenceFailure(
          PlatformException(
            code: 'GENERATE_FAILED',
            message: message.toLowerCase(),
          ),
        ),
        InferenceFailureKind.contextLimit,
      );
      expect(
        classifyInferenceFailure(
          PlatformException(
            code: 'GENERATE_FAILED',
            message: 'native crash in decoder',
          ),
        ),
        InferenceFailureKind.unknown,
      );
    });

    test(
      'classifies invalid output, interrupted stream, and unknown errors',
      () {
        expect(
          classifyInferenceFailure(const FormatException('bad json')),
          InferenceFailureKind.invalidOutput,
        );
        expect(
          classifyInferenceFailure(
            const InferenceEngineException(
              code: 'STREAM_ABORT',
              message: 'aborted',
            ),
          ),
          InferenceFailureKind.interruptedStream,
        );
        expect(
          classifyInferenceFailure(StateError('unexpected')),
          InferenceFailureKind.unknown,
        );
        expect(
          inferenceFailureMessage(InferenceFailureKind.unknown),
          isNot(contains('unexpected')),
        );
      },
    );
  });
}
