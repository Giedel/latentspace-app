import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/runtime/budget/inference_budget_policy.dart';
import 'package:latentspace/core/ai/runtime/inference_coordinator.dart';
import 'package:latentspace/core/ai/runtime/inference_failure.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_engine.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_turn.dart';

class _PromptEngine implements InferenceEngine {
  final started = <String>[];
  final streams = <StreamController<Object>>[];
  int cancels = 0;

  @override
  Future<void> loadModel(String modelPath) async {}

  Stream<T> open<T extends Object>(String label) {
    started.add(label);
    final controller = StreamController<Object>();
    streams.add(controller);
    return controller.stream.cast<T>();
  }

  @override
  Stream<String> generate(String prompt) => open(prompt);

  @override
  Future<void> cancel() async {
    cancels++;
    await streams.last.close();
  }

  @override
  Future<void> dispose() async {}
}

class _StructuredEngine extends _PromptEngine
    implements StructuredInferenceEngine {
  @override
  Stream<InferenceTurnEvent> generateTurn(InferenceTurnRequest request) =>
      open((request.messages.last as InferenceUserMessage).text);
}

void main() {
  InferenceOperation operation(String id) =>
      InferenceOperation(id: id, kind: InferenceOperationKind.agentTask);
  InferenceTurnRequest turn(String text) => InferenceTurnRequest(
    systemInstruction: 'Rules',
    messages: [InferenceUserMessage(text)],
  );
  Matcher failsWith(InferenceFailureKind kind) => throwsA(
    isA<InferenceFailureException>().having((e) => e.kind, 'kind', kind),
  );

  Future<InferenceCoordinator> loaded(
    InferenceEngine engine, {
    InferenceBudgetPolicy? policy,
  }) async {
    final coordinator = InferenceCoordinator(engine, budgetPolicy: policy);
    await coordinator.loadModel('model');
    return coordinator;
  }

  test('turns and prompts share one first-in, first-out queue', () async {
    final engine = _StructuredEngine();
    final coordinator = await loaded(engine);
    final first = coordinator
        .generateTurn(operation: operation('a'), request: turn('turn'))
        .toList();
    final second = coordinator
        .generate(operation: operation('b'), prompt: 'prompt')
        .toList();
    await pumpEventQueue();
    expect(engine.started, ['turn']);
    expect(coordinator.queuedOwnerIds, ['b']);

    engine.streams.single.add(const InferenceTextDelta('hi'));
    await engine.streams.single.close();
    expect((await first).single, isA<InferenceTextDelta>());
    await pumpEventQueue();
    expect(engine.started, ['turn', 'prompt']);
    await engine.streams.last.close();
    expect(await second, isEmpty);
    expect(coordinator.isGenerating, isFalse);
  });

  test('cancels an active turn and releases the runtime', () async {
    final engine = _StructuredEngine();
    final coordinator = await loaded(engine);
    final result = expectLater(
      coordinator
          .generateTurn(operation: operation('a'), request: turn('turn'))
          .toList(),
      throwsA(isA<InferenceCancelledException>()),
    );
    await pumpEventQueue();
    expect(await coordinator.cancel(operation('other')), isFalse);
    expect(await coordinator.cancel(operation('a')), isTrue);
    await result;
    expect(engine.cancels, 1);
    expect(coordinator.isGenerating, isFalse);
  });

  test('a cancelled queued turn never reaches the engine', () async {
    final engine = _StructuredEngine();
    final coordinator = await loaded(engine);
    final first = coordinator
        .generateTurn(operation: operation('a'), request: turn('first'))
        .toList();
    final second = expectLater(
      coordinator
          .generateTurn(operation: operation('b'), request: turn('second'))
          .toList(),
      throwsA(isA<InferenceCancelledException>()),
    );
    await pumpEventQueue();
    await coordinator.cancel(operation('b'));
    await second;
    await engine.streams.single.close();
    await first;
    expect(engine.started, ['first']);
  });

  test('rejects turns that cannot run without calling the engine', () async {
    final engine = _StructuredEngine();
    await expectLater(
      InferenceCoordinator(engine)
          .generateTurn(operation: operation('a'), request: turn('x'))
          .toList(),
      failsWith(InferenceFailureKind.modelUnavailable),
    );

    final small = await loaded(
      engine,
      policy: InferenceBudgetPolicy(
        inputLimitTokens: 40,
        safetyMarginTokens: 0,
      ),
    );
    await expectLater(
      small
          .generateTurn(operation: operation('a'), request: turn('word ' * 90))
          .toList(),
      failsWith(InferenceFailureKind.contextLimit),
    );
    expect(engine.started, isEmpty);

    final promptOnly = await loaded(_PromptEngine());
    await expectLater(
      promptOnly
          .generateTurn(operation: operation('a'), request: turn('x'))
          .toList(),
      throwsA(
        isA<InferenceEngineException>().having(
          (e) => e.code,
          'code',
          'UNSUPPORTED',
        ),
      ),
    );
  });
}
