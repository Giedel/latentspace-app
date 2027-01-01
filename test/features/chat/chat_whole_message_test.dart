import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/runtime/inference_coordinator.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_turn.dart';
import 'package:latentspace/core/conversations/conversation_status.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/agent/models/agent_task_session_state.dart';
import 'package:latentspace/features/chat/controllers/chat_controller.dart';
import 'package:latentspace/features/chat/models/chat_state.dart';

import '../../helpers/test_database.dart';

/// Each turn stays open until the test has written all of it.
class _Engine implements StructuredInferenceEngine {
  final requests = <InferenceTurnRequest>[];
  late StreamController<InferenceTurnEvent> turn;

  @override
  Stream<InferenceTurnEvent> generateTurn(InferenceTurnRequest request) {
    requests.add(request);
    return (turn = StreamController()).stream;
  }

  @override
  Future<void> cancel() async => unawaited(turn.close());

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

/// One message from the first word to the saved outcome, with the real runner,
/// gateway, tools and database.
void main() {
  late AppDatabase database;
  late _Engine engine;
  late ProviderContainer container;

  setUp(() async {
    database = createTestDatabase();
    engine = _Engine();
    final inference = InferenceCoordinator(engine);
    await inference.loadModel('model');
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        inferenceCoordinatorProvider.overrideWithValue(inference),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await database.close();
  });

  ChatController chat() => container.read(chatControllerProvider.notifier);
  ChatState state() => container.read(chatControllerProvider);

  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 400 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(done(), isTrue, reason: 'Timed out');
  }

  /// Ends the current turn and waits for the next one.
  Future<void> then(List<InferenceTurnEvent> events) async {
    final count = engine.requests.length;
    events.forEach(engine.turn.add);
    unawaited(engine.turn.close());
    await until(() => engine.requests.length > count);
  }

  InferenceToolCallsRequested call(
    String name,
    Map<String, Object?> arguments,
  ) => InferenceToolCallsRequested([
    InferenceToolCall(name: name, arguments: arguments),
  ]);

  Future<List<AgentTask>> tasks() =>
      database.agentTaskDao.getByStatuses(AgentTaskStatus.all);

  Future<void> send(String text) async {
    await chat().sendMessage(text);
    await until(() => engine.requests.isNotEmpty);
  }

  test('words, a change and the answer become one message', () async {
    await send('Save a note about my trip');
    expect(state().agent.phase, AgentSessionPhase.idle);
    engine.turn.add(const InferenceTextDelta('I will save it.'));
    await until(() => state().streamingContent == 'I will save it.');
    expect(state().hasActiveAgent, isFalse, reason: 'it is only talking');

    await then([
      call('inspectDomain', {'domain': 'notes', 'action': 'add'}),
    ]);
    expect(state().hasActiveAgent, isTrue);
    expect(state().agent.introduction, 'I will save it.');
    expect(await tasks(), hasLength(1), reason: 'it is going to add a note');

    await then([
      call('create_note', {'title': 'Trip', 'content': 'Pack'}),
    ]);
    expect(await tasks(), hasLength(1));
    engine.turn.add(const InferenceTextDelta('Saved it.'));
    await until(
      () => state().streamingContent == 'I will save it.\n\nSaved it.',
    );
    unawaited(engine.turn.close());
    await until(() => !state().isBusy);

    expect(state().agent.phase, AgentSessionPhase.completed);
    final task = (await tasks()).single;
    expect(task.status, AgentTaskStatus.completed);
    expect(task.resultPayload, 'Saved it.');
    await until(
      () => state().messages.last.status == ConversationMessageStatus.completed,
    );
    expect(state().messages.last.content, 'I will save it.\n\nSaved it.');
    expect(
      await container.read(notesServiceProvider).listActiveNotes(),
      hasLength(1),
    );
  });

  test('Stop while it is talking keeps its words and no record', () async {
    await send('Tell me a story');
    engine.turn.add(const InferenceTextDelta('Once'));
    await until(() => state().streamingContent == 'Once');
    await chat().stop();

    expect(state().isBusy, isFalse);
    expect(state().errorMessage, isNull);
    expect(state().agent.phase, AgentSessionPhase.idle);
    expect(await tasks(), isEmpty);
    await until(
      () => state().messages.last.status == ConversationMessageStatus.cancelled,
    );
    expect(state().messages.last.content, 'Once');
  });

  test('the same Stop ends a task', () async {
    await send('Save a note about my trip');
    await then([
      call('inspectDomain', {'domain': 'notes', 'action': 'add'}),
    ]);
    await then([
      call('create_note', {'title': 'Trip', 'content': 'Pack'}),
    ]);
    await chat().stop();
    await until(() => !state().isBusy);

    expect(state().agent.phase, AgentSessionPhase.cancelled);
    expect((await tasks()).single.status, AgentTaskStatus.cancelled);
  });
}
