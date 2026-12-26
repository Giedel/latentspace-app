import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_runner_models.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_engine.dart';
import 'package:latentspace/core/ai/runtime/model_manager/model_runtime_controller.dart';
import 'package:latentspace/core/ai/runtime/model_manager/model_runtime_state.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/agent/models/agent_task_session_state.dart';
import 'package:latentspace/features/chat/controllers/chat_controller.dart';
import 'package:latentspace/features/chat/models/chat_state.dart';

import '../../helpers/test_database.dart';

class _QueueEngine implements InferenceEngine {
  _QueueEngine(this._responses);

  final List<String> _responses;
  final List<String> prompts = [];
  int _index = 0;

  @override
  Future<void> loadModel(String modelPath) async {}

  @override
  Stream<String> generate(String prompt) {
    prompts.add(prompt);
    return Stream.value(_responses[_index++]);
  }

  @override
  Future<void> cancel() async {}

  @override
  Future<void> dispose() async {}
}

Future<void> _waitFor(
  ProviderContainer container,
  bool Function(ChatState state) predicate,
) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (DateTime.now().isBefore(deadline)) {
    if (predicate(container.read(chatControllerProvider))) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  throw StateError('Timed out waiting for ChatController state');
}

void main() {
  late AppDatabase db;

  setUp(() {
    db = createTestDatabase();
  });

  tearDown(() async {
    await db.close();
  });

  ProviderContainer buildContainer(_QueueEngine engine) {
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        inferenceEngineProvider.overrideWithValue(engine),
      ],
    );
    container.read(modelRuntimeControllerProvider.notifier).state =
        const ModelRuntimeState(status: ModelRuntimeStatus.ready);
    addTearDown(container.dispose);
    return container;
  }

  test(
    'ordinary question stays on fast chat path with zero agent tasks',
    () async {
      final engine = _QueueEngine([
        'Photosynthesis converts sunlight to energy.',
      ]);
      final container = buildContainer(engine);
      final chat = container.read(chatControllerProvider.notifier);

      await chat.sendMessage('What is photosynthesis?');
      await _waitFor(container, (s) => !s.isGenerating);

      final tasks = await db.agentTaskDao.getByStatuses(AgentTaskStatus.all);
      expect(tasks, isEmpty);
      expect(
        container.read(chatControllerProvider).messages.last.content,
        contains('Photosynthesis'),
      );
    },
  );

  test('natural action request routes through AgentRunner and enforces permissions', () async {
    final engine = _QueueEngine([
      jsonEncode({
        'understanding': 'Create a meeting note',
        'proposed_actions': ['Create a note titled Meeting'],
      }),
      jsonEncode({
        'type': 'tool_call',
        'tool': 'create_note',
        'arguments': {'title': 'Meeting', 'content': 'Project sync notes'},
      }),
      jsonEncode({'type': 'final_answer', 'answer': 'Created Meeting note.'}),
    ]);
    final container = buildContainer(engine);
    final chat = container.read(chatControllerProvider.notifier);

    final sendFuture = chat.sendMessage('Create a note about my meeting.');

    // Understanding approval must appear first and must NOT create the note.
    await _waitFor(
      container,
      (s) => s.agent.phase == AgentSessionPhase.awaitingUnderstanding,
    );
    expect(
      await container.read(notesServiceProvider).listActiveNotes(),
      isEmpty,
    );

    chat.approveUnderstanding();

    // Understanding approval does NOT grant tool permission.
    await _waitFor(
      container,
      (s) => s.agent.phase == AgentSessionPhase.awaitingPermission,
    );
    expect(
      await container.read(notesServiceProvider).listActiveNotes(),
      isEmpty,
    );

    chat.resolvePermission(ToolPermissionGrant.allowOnce);
    await sendFuture;

    final notes = await container.read(notesServiceProvider).listActiveNotes();
    expect(notes, hasLength(1));
    expect(notes.single.title, 'Meeting');
    final state = container.read(chatControllerProvider);
    expect(state.agent.phase, AgentSessionPhase.completed);
    expect(state.messages.last.content, 'Created Meeting note.');

    // Follow-up request routes back into AgentRunner with conversation context.
    engine._responses.addAll([
      jsonEncode({
        'understanding': 'Update the meeting note',
        'proposed_actions': ['Update note'],
      }),
      jsonEncode({'type': 'final_answer', 'answer': 'Updated it.'}),
    ]);
    final followUp = chat.sendMessage('Update the first one.');
    await _waitFor(
      container,
      (s) => s.agent.phase == AgentSessionPhase.awaitingUnderstanding,
    );
    expect(engine.prompts.last, contains('Recent conversation'));
    expect(engine.prompts.last, contains('Created Meeting note.'));
    chat.approveUnderstanding();
    await followUp;
  });

  test(
    'denying permission on auto-routed write leaves zero side effects',
    () async {
      final engine = _QueueEngine([
        jsonEncode({
          'understanding': 'Create a note',
          'proposed_actions': ['Create a note'],
        }),
        jsonEncode({
          'type': 'tool_call',
          'tool': 'create_note',
          'arguments': {'title': 'Denied', 'content': 'Must not exist'},
        }),
        jsonEncode({'type': 'final_answer', 'answer': 'Skipped.'}),
      ]);
      final container = buildContainer(engine);
      final chat = container.read(chatControllerProvider.notifier);

      final sendFuture = chat.sendMessage('Create a note about my ideas.');
      await _waitFor(
        container,
        (s) => s.agent.phase == AgentSessionPhase.awaitingUnderstanding,
      );
      chat.approveUnderstanding();

      await _waitFor(
        container,
        (s) => s.agent.phase == AgentSessionPhase.awaitingPermission,
      );
      chat.resolvePermission(ToolPermissionGrant.deny);
      await sendFuture;

      expect(
        await container.read(notesServiceProvider).listActiveNotes(),
        isEmpty,
      );
      final call = (await db.agentToolCallDao.getForTask(
        container.read(chatControllerProvider).agent.taskId!,
      )).single;
      expect(call.approvalState, ApprovalState.denied);
    },
  );
}
