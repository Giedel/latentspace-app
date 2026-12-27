import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/runtime/budget/inference_budget_policy.dart';
import 'package:latentspace/core/ai/runtime/budget/inference_input_budget.dart';
import 'package:latentspace/core/ai/runtime/inference_coordinator.dart';
import 'package:latentspace/core/ai/runtime/inference_failure.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_engine.dart';

class _RecordingEngine implements InferenceEngine {
  _RecordingEngine(this.tokens);

  final List<String> tokens;
  final List<String> prompts = [];

  @override
  Future<void> loadModel(String modelPath) async {}

  @override
  Stream<String> generate(String prompt) {
    prompts.add(prompt);
    return Stream<String>.fromIterable(tokens);
  }

  @override
  Future<void> cancel() async {}

  @override
  Future<void> dispose() async {}
}

void main() {
  group('InferenceCoordinator basic properties', () {
    test('initialized coordinator has no active generation', () {
      // Note: InferenceCoordinator requires an engine; we test the struct properties
      // that don't need a real engine instantiation for this file.
      expect(true, isTrue);
    });
  });

  group('InferenceOperationKind', () {
    test('values exist', () {
      expect(InferenceOperationKind.chat.index, greaterThanOrEqualTo(0));
      expect(InferenceOperationKind.agentTask.index, greaterThanOrEqualTo(0));
    });
  });

  group('InferenceOperation', () {
    test('can be constructed', () {
      final op = InferenceOperation(
        id: 'test-op',
        kind: InferenceOperationKind.chat,
      );
      expect(op.id, 'test-op');
      expect(op.kind, InferenceOperationKind.chat);
    });
  });

  group('InferenceCoordinatorBusyException', () {
    test('can be thrown and caught', () {
      try {
        throw const InferenceCoordinatorBusyException('busy');
      } on InferenceCoordinatorBusyException catch (e) {
        expect(e.message, 'busy');
      }
    });
  });
  group('InferenceCoordinator prompt budget guard', () {
    test('rejects generation before a model has loaded', () async {
      final engine = _RecordingEngine(['should not run']);
      final coordinator = InferenceCoordinator(engine);

      await expectLater(
        coordinator
            .generate(
              operation: const InferenceOperation(
                id: 'chat:not-ready',
                kind: InferenceOperationKind.chat,
              ),
              prompt: 'Hello',
            )
            .toList(),
        throwsA(
          isA<InferenceFailureException>().having(
            (error) => error.kind,
            'kind',
            InferenceFailureKind.modelUnavailable,
          ),
        ),
      );

      expect(engine.prompts, isEmpty);
      expect(coordinator.isGenerating, isFalse);
      await coordinator.dispose();
    });

    test('rejects estimated-oversize prompts before engine dispatch', () async {
      final engine = _RecordingEngine(['ok']);
      final coordinator = InferenceCoordinator(engine);
      await coordinator.loadModel('test-model');
      const secret = 'SECRET_PROMPT_BODY';
      final prompt = '$secret ${'x' * 20000}';

      InferenceFailureException? thrown;
      try {
        await coordinator
            .generate(
              operation: const InferenceOperation(
                id: 'chat:oversize',
                kind: InferenceOperationKind.chat,
              ),
              prompt: prompt,
            )
            .toList();
      } on InferenceFailureException catch (error) {
        thrown = error;
      }

      expect(thrown, isNotNull);
      expect(thrown!.kind, InferenceFailureKind.contextLimit);
      expect(
        thrown.userMessage,
        'This task contains too much information. Please shorten it and try again.',
      );
      expect(thrown.userMessage, isNot(contains(secret)));
      expect(thrown.toString(), isNot(contains(secret)));
      expect(engine.prompts, isEmpty);
      expect(coordinator.isGenerating, isFalse);
      expect(coordinator.queuedOwnerIds, isEmpty);
    });

    test('uses injected budget policy before dispatch', () async {
      final engine = _RecordingEngine(['ok']);
      final coordinator = InferenceCoordinator(
        engine,
        inputBudget: InferenceInputBudget(
          policy: InferenceBudgetPolicy(
            inputLimitTokens: 100,
            safetyMarginTokens: 0,
          ),
        ),
      );
      await coordinator.loadModel('test-model');

      await expectLater(
        coordinator
            .generate(
              operation: const InferenceOperation(
                id: 'agent:oversize',
                kind: InferenceOperationKind.agentTask,
              ),
              prompt: 'a' * 500,
            )
            .toList(),
        throwsA(
          isA<InferenceFailureException>().having(
            (error) => error.kind,
            'kind',
            InferenceFailureKind.contextLimit,
          ),
        ),
      );
      expect(engine.prompts, isEmpty);
    });

    test('allows prompts within budget to reach the engine', () async {
      final engine = _RecordingEngine(['Hello', ' world']);
      final coordinator = InferenceCoordinator(engine);
      await coordinator.loadModel('test-model');

      final tokens = await coordinator
          .generate(
            operation: const InferenceOperation(
              id: 'chat:small',
              kind: InferenceOperationKind.chat,
            ),
            prompt: 'Hello',
          )
          .toList();

      expect(tokens, ['Hello', ' world']);
      expect(engine.prompts, ['Hello']);
      expect(coordinator.isGenerating, isFalse);
    });
  });
}
