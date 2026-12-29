import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_runner_models.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_turn.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/agent/models/agent_task_session_state.dart';
import 'package:latentspace/features/chat/controllers/chat_controller.dart';
import 'package:latentspace/features/chat/models/chat_state.dart';

import '../../helpers/ready_inference.dart';
import '../../helpers/test_database.dart';

/// Replays one event per turn.
class _Engine implements StructuredInferenceEngine {
  _Engine(this._script);

  final List<InferenceTurnEvent> _script;

  @override
  Stream<InferenceTurnEvent> generateTurn(InferenceTurnRequest request) =>
      Stream.value(_script.removeAt(0));

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

InferenceTurnEvent _call(String name, Map<String, Object?> arguments) =>
    InferenceToolCallsRequested([
      InferenceToolCall(name: name, arguments: arguments),
    ]);

/// From a typed message to the changed data, with only the model replaced.
void main() {
  late AppDatabase db;

  setUp(() => db = createTestDatabase());
  tearDown(() => db.close());

  ProviderContainer build(List<InferenceTurnEvent> script) {
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        inferenceCoordinatorProvider.overrideWithValue(
          readyInferenceCoordinator(_Engine(script)),
        ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  Future<ChatState> until(
    ProviderContainer container,
    bool Function(ChatState state) done,
  ) async {
    for (var i = 0; i < 500; i++) {
      final state = container.read(chatControllerProvider);
      if (done(state)) return state;
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    fail('Timed out');
  }

  test('a message can add a note without asking', () async {
    final container = build([
      _call('inspectDomain', const {'domain': 'library', 'action': 'add'}),
      _call('create_note', const {
        'title': 'Meeting',
        'content': 'Project sync notes',
      }),
      const InferenceTextDelta('I saved the note.'),
    ]);

    await container
        .read(chatControllerProvider.notifier)
        .sendMessage('Create a note titled Meeting: Project sync notes');
    final state = await until(container, (state) => !state.isBusy);

    expect(state.agent.phase, AgentSessionPhase.completed);
    final note =
        (await container.read(notesServiceProvider).listActiveNotes()).single;
    expect(note.title, 'Meeting');
    final call = (await db.agentToolCallDao.getForTask(state.agent.taskId!))
        .single;
    expect(call.toolName, 'create_note');
    expect(call.approvalState, ApprovalState.notRequired);
    await until(
      container,
      (state) => state.messages.last.content.contains('I saved the note.'),
    );
  });

  test('a message cannot delete a note when the user says no', () async {
    final container = build([
      _call('inspectDomain', const {'domain': 'library', 'action': 'delete'}),
      _call('delete_note', const {'item': 'Ideas'}),
    ]);
    final notes = container.read(notesServiceProvider);
    await notes.createNote(title: 'Ideas', content: 'Kept');

    final chat = container.read(chatControllerProvider.notifier);
    await chat.sendMessage('Delete my Ideas note');
    final asking = await until(
      container,
      (state) => state.agent.phase == AgentSessionPhase.awaitingPermission,
    );
    expect(asking.agent.permissionRequest!.toolName, 'delete_note');
    chat.resolvePermission(ToolPermissionGrant.deny);
    final state = await until(container, (state) => !state.isBusy);

    expect(await notes.listActiveNotes(), hasLength(1));
    final call = (await db.agentToolCallDao.getForTask(state.agent.taskId!))
        .single;
    expect(call.approvalState, ApprovalState.denied);
  });

  test('an answer needs no agent task', () async {
    final container = build([const InferenceTextDelta('Plants use sunlight.')]);

    await container
        .read(chatControllerProvider.notifier)
        .sendMessage('What is photosynthesis?');
    await until(container, (state) => !state.isBusy);

    expect(await db.agentTaskDao.getByStatuses(AgentTaskStatus.all), isEmpty);
  });
}
