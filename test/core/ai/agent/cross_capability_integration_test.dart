import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_runner.dart';
import 'package:latentspace/core/ai/agent/agent_runner_models.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_engine.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/database/repositories/agent_event_repository.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';
import 'package:latentspace/core/memory/memory_models.dart';
import 'package:latentspace/core/memory/memory_retriever.dart';
import 'package:latentspace/core/services/service_providers.dart';

import '../../../helpers/ready_inference.dart';
import '../../../helpers/test_database.dart';

class _ScriptedEngine implements InferenceEngine {
  _ScriptedEngine(this._responses);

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

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late SettingsRepository settings;

  setUp(() async {
    db = createTestDatabase();
    container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    settings = SettingsRepository(db.settingsDao);
    await settings.setPermissionPromptMode(PermissionPromptMode.askDestructive);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  AgentRunner buildRunner(_ScriptedEngine engine) {
    return AgentRunner(
      inferenceCoordinator: readyInferenceCoordinator(engine),
      toolRegistry: container.read(toolRegistryProvider),
      taskRepository: AgentTaskRepository(db.agentTaskDao),
      eventRepository: AgentEventRepository(db.agentEventDao),
      toolCallDao: db.agentToolCallDao,
      settingsRepository: settings,
      memoryRetriever: container.read(memoryRetrieverProvider),
    );
  }

  test(
    'combines memory retrieval, notes read, and todo creation safely',
    () async {
      final memoryService = container.read(memoryServiceProvider);
      final notesService = container.read(notesServiceProvider);

      await memoryService.contribute(
        const MemoryContribution(
          value: 'Weekly release checklist is in Release Notes',
          kind: MemoryKind.fact,
          tags: ['release', 'checklist'],
          source: MemorySource(type: MemorySourceType.user, label: 'User'),
        ),
      );
      final note = await notesService.createNote(
        title: 'Release Notes',
        content: 'Run full test suite before tagging',
      );

      final engine = _ScriptedEngine([
        jsonEncode({
          'understanding': 'Read Release Notes and create a checklist todo',
          'proposed_actions': ['Read note', 'Create todo'],
        }),
        jsonEncode({
          'type': 'tool_call',
          'tool': 'read_note',
          'arguments': {'id': note.id},
        }),
        jsonEncode({
          'type': 'tool_call',
          'tool': 'create_todo',
          'arguments': {'title': 'Run full test suite before tagging'},
        }),
        jsonEncode({
          'type': 'final_answer',
          'answer': 'Created todo from Release Notes',
        }),
      ]);

      final result = await buildRunner(engine).runTask(
        userRequest: 'Check my release checklist and add a todo',
        onUnderstandingConfirmation: (_) async =>
            const UnderstandingDecision.approve(),
        onPermissionRequest: (_) async => true,
      );

      expect(result.status, AgentTaskStatus.completed);
      expect(
        engine.prompts.first,
        contains('Weekly release checklist is in Release Notes'),
      );
      final todos = await db.todoItemDao.getActiveTodos();
      expect(todos, hasLength(1));
      expect(todos.single.title, 'Run full test suite before tagging');

      final calls = await db.agentToolCallDao.getForTask(result.taskId);
      expect(calls.map((c) => c.toolName), ['read_note', 'create_todo']);
      expect(calls[0].approvalState, ApprovalState.notRequired);
      // Changes inside the app run without asking in the default mode.
      expect(calls[1].approvalState, ApprovalState.notRequired);
    },
  );

  test(
    'enforces workspace and sensitivity isolation across real memory tools',
    () async {
      await db.workspaceDao.insertWorkspace(
        WorkspacesCompanion.insert(
          id: 'ws-a',
          name: 'Workspace A',
          rootUri: 'content://tree/ws-a',
          createdAt: DateTime.utc(2026, 12, 25),
          updatedAt: DateTime.utc(2026, 12, 25),
        ),
      );
      await db.workspaceDao.insertWorkspace(
        WorkspacesCompanion.insert(
          id: 'ws-b',
          name: 'Workspace B',
          rootUri: 'content://tree/ws-b',
          createdAt: DateTime.utc(2026, 12, 25),
          updatedAt: DateTime.utc(2026, 12, 25),
        ),
      );

      final memoryService = container.read(memoryServiceProvider);
      await memoryService.contribute(
        const MemoryContribution(
          value: 'Workspace A allowed budget rule',
          kind: MemoryKind.fact,
          workspaceId: 'ws-a',
          tags: ['budget'],
          source: MemorySource(type: MemorySourceType.user, label: 'A'),
        ),
      );
      final foreign = await memoryService.contribute(
        const MemoryContribution(
          value: 'Workspace B secret budget rule',
          kind: MemoryKind.fact,
          workspaceId: 'ws-b',
          tags: ['budget'],
          source: MemorySource(type: MemorySourceType.user, label: 'B'),
        ),
      );
      final sensitive = await memoryService.contribute(
        const MemoryContribution(
          value: 'Sensitive budget detail',
          kind: MemoryKind.fact,
          workspaceId: 'ws-a',
          sensitivity: MemorySensitivity.sensitive,
          tags: ['budget'],
          source: MemorySource(type: MemorySourceType.user, label: 'A'),
        ),
      );

      final engine = _ScriptedEngine([
        jsonEncode({
          'understanding': 'Attempt reading foreign and sensitive memories',
          'proposed_actions': ['Read memory'],
        }),
        jsonEncode({
          'type': 'tool_call',
          'tool': 'read_memory',
          'arguments': {'id': foreign.item.id},
        }),
        jsonEncode({
          'type': 'tool_call',
          'tool': 'read_memory',
          'arguments': {'id': sensitive.item.id},
        }),
        for (var i = 0; i < 2; i++)
          jsonEncode({'type': 'final_answer', 'answer': 'Restricted'}),
      ]);

      final result = await buildRunner(engine).runTask(
        userRequest: 'Check workspace budget memory',
        workspaceId: 'ws-a',
        onUnderstandingConfirmation: (_) async =>
            const UnderstandingDecision.approve(),
      );

      expect(result.status, AgentTaskStatus.failed);
      expect(result.finalAnswer, isNull);
      // Prompt only contains allowed workspace-A normal memory.
      expect(engine.prompts.first, contains('Workspace A allowed budget rule'));
      expect(engine.prompts.first, isNot(contains('Workspace B secret')));
      expect(engine.prompts.first, isNot(contains('Sensitive budget detail')));

      // Both disallowed reads fail safely without leaking values.
      final calls = await db.agentToolCallDao.getForTask(result.taskId);
      expect(calls, hasLength(2));
      for (final call in calls) {
        expect(call.errorDetails, isNotNull);
        expect(call.resultJson, isNot(contains('Workspace B secret')));
        expect(call.resultJson, isNot(contains('Sensitive budget detail')));
      }
    },
  );

  test(
    'records error honestly after todo creation without losing prior action',
    () async {
      final engine = _ScriptedEngine([
        jsonEncode({
          'understanding': 'Create todo then inspect',
          'proposed_actions': ['Create todo', 'Read missing todo'],
        }),
        jsonEncode({
          'type': 'tool_call',
          'tool': 'create_todo',
          'arguments': {'title': 'Pay electricity bill'},
        }),
        jsonEncode({
          'type': 'tool_call',
          'tool': 'read_todo',
          'arguments': {'id': 'missing-id'},
        }),
        for (var i = 0; i < 2; i++)
          jsonEncode({
            'type': 'final_answer',
            'answer': 'Todo exists; follow-up read failed',
          }),
      ]);

      final result = await buildRunner(engine).runTask(
        userRequest: 'Add bill todo',
        onUnderstandingConfirmation: (_) async =>
            const UnderstandingDecision.approve(),
        onPermissionRequest: (_) async => true,
      );

      expect(result.status, AgentTaskStatus.failed);
      final todos = await db.todoItemDao.getActiveTodos();
      expect(todos, hasLength(1));
      expect(todos.single.title, 'Pay electricity bill');

      final calls = await db.agentToolCallDao.getForTask(result.taskId);
      expect(calls, hasLength(2));
      expect(calls[0].errorDetails, isNull);
      expect(calls[1].errorDetails, isNotNull);
      // Next prompt carries both the created Todo observation and the error.
      expect(engine.prompts.last, contains('Pay electricity bill'));
      expect(engine.prompts.last, contains('"is_error":true'));
      expect(
        engine.prompts.last,
        isNot(contains(MemoryRetriever.promptHeader)),
      );
    },
  );

  test(
    'denied write executes zero side effects and model failure never completes',
    () async {
      final notesService = container.read(notesServiceProvider);
      final note = await notesService.createNote(title: 'Kept', content: '');
      final engine = _ScriptedEngine([
        jsonEncode({
          'understanding': 'Delete a note',
          'proposed_actions': ['Delete note'],
        }),
        jsonEncode({
          'type': 'tool_call',
          'tool': 'delete_note',
          'arguments': {'id': note.id},
        }),
        jsonEncode({'type': 'final_answer', 'answer': 'Skipped denied write'}),
      ]);

      final deniedRun = await buildRunner(engine).runTask(
        userRequest: 'Delete a note',
        onUnderstandingConfirmation: (_) async =>
            const UnderstandingDecision.approve(),
        onPermissionRequest: (_) async => false,
      );
      expect(deniedRun.status, AgentTaskStatus.completed);
      expect(deniedRun.finalAnswer, "Okay, I won't do that.");
      expect(await notesService.listActiveNotes(), hasLength(1));
      final call = (await db.agentToolCallDao.getForTask(deniedRun.taskId))
          .single;
      expect(call.approvalState, ApprovalState.denied);

      // Model failure must never mark task completed.
      final failingRunner = buildRunner(
        _ScriptedEngine([
          jsonEncode({
            'understanding': 'Fail mid-task',
            'proposed_actions': ['Run'],
          }),
        ]),
      );
      final failedRun = await failingRunner.runTask(
        userRequest: 'Fail on step 1',
        onUnderstandingConfirmation: (_) async =>
            const UnderstandingDecision.approve(),
      );
      expect(failedRun.status, AgentTaskStatus.failed);
      expect(failedRun.status, isNot(AgentTaskStatus.completed));
    },
  );
}
