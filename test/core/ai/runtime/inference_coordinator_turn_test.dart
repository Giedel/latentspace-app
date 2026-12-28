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

/// Keeps working after a cancel, like LiteRT-LM while it reads a prompt.
class _SlowToStopEngine extends _PromptEngine {
  @override
  Future<void> cancel() async => cancels++;
}

class _StructuredEngine extends _PromptEngine
    implements StructuredInferenceEngine {
  @override
  Stream<InferenceTurnEvent> generateTurn(InferenceTurnRequest request) =>
      open((request.messages.last as InferenceUserMessage).text);

  @override
  Future<void> prepareTurn(InferenceTurnPreface preface) =>
      open<Object>('prepare').drain<void>();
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

  test(
    'a turn waits for a running preparation, a queued one is dropped',
    () async {
      final engine = _StructuredEngine();
      final coordinator = await loaded(engine);
      final preface = turn('x').preface;
      final first = coordinator.prepareTurn(
        operation: operation('p1'),
        preface: preface,
      );
      final replaced = expectLater(
        coordinator.prepareTurn(operation: operation('p2'), preface: preface),
        throwsA(isA<InferenceCancelledException>()),
      );
      final answer = coordinator
          .generateTurn(operation: operation('a'), request: turn('turn'))
          .toList();
      await pumpEventQueue();
      expect(engine.started, ['prepare']);
      await coordinator.cancel(operation('p2'));
      await replaced;

      await engine.streams.last.close();
      await first;
      await pumpEventQueue();
      expect(engine.started, ['prepare', 'turn']);
      await engine.streams.last.close();
      await answer;
    },
  );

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

  test('cancelling ends the request before a slow engine stops', () async {
    final engine = _SlowToStopEngine();
    final coordinator = await loaded(engine);
    final cancelled = expectLater(
      coordinator.generate(operation: operation('a'), prompt: 'a').toList(),
      throwsA(isA<InferenceCancelledException>()),
    );
    await pumpEventQueue();
    await coordinator.cancel(operation('a'));
    await cancelled;

    final next = coordinator
        .generate(operation: operation('b'), prompt: 'b')
        .toList();
    await pumpEventQueue();
    expect(engine.started, ['a'], reason: 'the engine is still busy');

    engine.streams.single.addError(StateError('cancelled'));
    await pumpEventQueue();
    expect(engine.started, ['a', 'b']);
    engine.streams.last.add('answer');
    await engine.streams.last.close();
    expect(await next, ['answer']);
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
