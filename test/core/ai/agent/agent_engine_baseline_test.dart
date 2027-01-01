// Pins what the agent engine did before its redesign, including what is wrong.
//
// These tests describe today's behaviour, not the wanted one. Each names the
// finding in docs/architecture/AGENT_ENGINE.md and the phase that changes it.
// That phase replaces the test on purpose: finding 1 in E-1 by
// agent_limits_test.dart, findings 11 and 12 in E-4 by
// execution_outcomes_test.dart and change_outcomes_test.dart.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_runner.dart';
import 'package:latentspace/core/ai/agent/agent_runner_models.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/gateway/action_directory.dart';
import 'package:latentspace/core/ai/agent/gateway/action_gateway.dart';
import 'package:latentspace/core/ai/agent/agent_conversation.dart';
import 'package:latentspace/core/ai/runtime/inference_coordinator.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_turn.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/database/repositories/agent_event_repository.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/chat/widgets/activity_disclosure.dart';

import '../../../helpers/test_database.dart';
import '../../notifications/fake_notification_gateway.dart';

InferenceToolCall _call(
  String name, [
  Map<String, Object?> arguments = const {},
]) => InferenceToolCall(name: name, arguments: arguments);

InferenceToolCall _open(String domain, String action) =>
    _call(ActionDirectory.inspectDomain, {'domain': domain, 'action': action});

/// Replays one reply per model turn.
class _Engine implements StructuredInferenceEngine {
  final script = <List<InferenceTurnEvent>>[];
  final requests = <InferenceTurnRequest>[];

  /// What the model does in its first turn. That turn is kept apart, so
  /// [requests] holds the turns after it.
  List<InferenceTurnEvent>? opening;
  late InferenceTurnRequest openingRequest;

  void calls(List<InferenceToolCall> calls) =>
      script.add([InferenceToolCallsRequested(calls)]);

  void says(String text) => script.add([InferenceTextDelta(text)]);

  @override
  Stream<InferenceTurnEvent> generateTurn(InferenceTurnRequest request) {
    if (opening case final events?) {
      opening = null;
      openingRequest = request;
      return Stream.fromIterable(events);
    }
    requests.add(request);
    return Stream.fromIterable(script.removeAt(0));
  }

  @override
  Future<void> cancel() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late FakeNotificationGateway notifications;
  late _Engine engine;
  late InferenceCoordinator inference;
  late AgentRunner runner;

  setUp(() async {
    db = createTestDatabase();
    notifications = FakeNotificationGateway();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        notificationGatewayProvider.overrideWithValue(notifications),
      ],
    );
    engine = _Engine();
    inference = InferenceCoordinator(engine);
    await inference.loadModel('model');
    runner = AgentRunner(
      inferenceCoordinator: inference,
      toolRegistry: container.read(toolRegistryProvider),
      taskRepository: AgentTaskRepository(db.agentTaskDao),
      eventRepository: AgentEventRepository(db.agentEventDao),
      toolCallDao: db.agentToolCallDao,
      settingsRepository: SettingsRepository(db.settingsDao),
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<AgentRunResult> run(InferenceToolCall opening) {
    engine.opening = [
      InferenceToolCallsRequested([opening]),
    ];
    return runner.runTask(
      userRequest: 'request',
      conversation: AgentConversation(
        gateway: ActionGateway(
          ActionDirectory(container.read(toolRegistryProvider)),
        ),
        budget: inference.inputBudget,
        instruction: 'Chat',
        history: const [],
        request: const InferenceUserMessage('request'),
      ),
      onPermissionDecision: (_) async => ToolPermissionGrant.allowOnce,
    );
  }

  Future<List<AgentTask>> tasks() =>
      db.agentTaskDao.getByStatuses(AgentTaskStatus.all);
  Future<List<AgentToolCall>> callsOf(AgentRunResult result) =>
      db.agentToolCallDao.getForTask(result.taskId);
  bool failed(AgentToolCall call) => call.errorDetails != null;

  Future<List<Note>> notes() =>
      container.read(notesServiceProvider).listActiveNotes();
  Future<void> note(String title) => container
      .read(notesServiceProvider)
      .createNote(title: title, content: 'Body');

  test('finding 2: a claim after a failure is stored as completed and shown as '
      'work (E-5)', () async {
    await note('Groceries');
    engine
      ..calls([
        _call('update_note', {'item': 'Groceries'}),
      ])
      ..says('I renamed it!');
    final result = await run(_open('notes', 'change'));
    final calls = await callsOf(result);

    expect(calls.map(failed), [true]);
    expect((await notes()).single.title, 'Groceries');
    expect((await tasks()).single.status, AgentTaskStatus.completed);
    expect(
      finishedActivityLabel(
        result.status,
        calls,
        elapsed: const Duration(seconds: 8),
      ),
      'Worked for 8s',
    );
  });

  test(
    'finding 3: a request with only a refused call leaves no trace (E-5)',
    () async {
      engine
        ..calls([_call('create_note')])
        ..says('I saved your note.');
      final result = await run(_open('notes', 'add'));

      expect(result.status, AgentTaskStatus.completed);
      expect(result.taskId, isEmpty);
      expect(await tasks(), isEmpty);
      expect(await notes(), isEmpty);
    },
  );

  test(
    'finding 4: later changes of a turn run after one failed (E-5)',
    () async {
      await note('Groceries');
      await note('Trip');
      engine
        ..calls([
          _call('update_note', {'item': 'Groceries'}),
          _call('update_note', {'item': 'Trip', 'title': 'Travel'}),
        ])
        ..says('Done.');
      final result = await run(_open('notes', 'change'));

      expect((await callsOf(result)).map(failed), [true, false]);
      expect((await notes()).map((note) => note.title), contains('Travel'));
    },
  );

  test(
    'finding 5: an identical failing call runs again and again (E-5)',
    () async {
      await note('Groceries');
      for (var i = 0; i < 4; i++) {
        engine.calls([
          _call('update_note', {'item': 'Groceries'}),
        ]);
      }
      engine.says('That did not work.');
      final result = await run(_open('notes', 'change'));

      expect((await callsOf(result)).map(failed), [true, true, true, true]);
    },
  );
}
