import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_coordinator.dart';
import 'package:latentspace/core/ai/agent/agent_runner.dart';
import 'package:latentspace/core/ai/agent/agent_runner_models.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/tools/notes/notes_tools.dart';
import 'package:latentspace/core/ai/agent/tools/tool_registry_factory.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_engine.dart';
import 'package:latentspace/core/cancellation/cancellation_cleanup_result.dart';
import 'package:latentspace/core/cancellation/cancelled_interaction_cleanup.dart';
import 'package:latentspace/core/conversations/conversation_manager.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/repositories/agent_event_repository.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';
import 'package:latentspace/core/database/repositories/workspace_repository.dart';
import 'package:latentspace/core/filesystem/file_snapshot_service.dart';
import 'package:latentspace/core/filesystem/filesystem_action_journal.dart';
import 'package:latentspace/core/filesystem/filesystem_reversal_handler.dart';
import 'package:latentspace/core/services/task_closeout.dart';
import 'package:latentspace/core/filesystem/snapshot_storage.dart';
import 'package:latentspace/core/filesystem/temp_directory_file_system.dart';
import 'package:latentspace/core/notes/notes_reversal_handler.dart';
import 'package:latentspace/core/notes/notes_service.dart';
import 'package:latentspace/core/reversal/journal_reversal_service.dart';
import 'package:latentspace/core/reversal/reversal_handler_registry.dart';
import 'package:latentspace/core/services/agent_workspace.dart';

import '../../../helpers/ready_inference.dart';
import '../../../helpers/reversal_test_doubles.dart';
import '../../../helpers/test_database.dart';

class _ScriptedInferenceEngine implements InferenceEngine {
  _ScriptedInferenceEngine(this._handlers);

  final List<Stream<String> Function(String prompt)> _handlers;
  final List<String> prompts = [];
  int _index = 0;

  @override
  Future<void> loadModel(String modelPath) async {}

  @override
  Stream<String> generate(String prompt) {
    prompts.add(prompt);
    if (_index >= _handlers.length) {
      throw StateError('No scripted response for prompt #$_index');
    }
    return _handlers[_index++](prompt);
  }

  @override
  Future<void> cancel() async {}

  @override
  Future<void> dispose() async {}
}

Stream<String> _emitText(String text) => Stream.fromIterable([text]);

void main() {
  late AppDatabase database;
  late Directory tempRoot;
  late Directory snapshotDir;
  late TempDirectoryFileSystem fileSystem;
  late DirectorySnapshotStorage storage;
  late FileSnapshotService snapshots;
  late FilesystemActionJournal filesystemActions;
  late String workspaceId;
  late AgentTaskRepository taskRepo;
  late AgentEventRepository eventRepo;
  late SettingsRepository settingsRepo;
  late NotesService notes;
  late ConversationManager conversations;
  late AgentWorkspace workspace;
  late Conversation conversation;
  late ConversationMessage userMessage;
  late ConversationMessage assistantMessage;

  setUp(() async {
    database = createTestDatabase();
    tempRoot = await Directory.systemTemp.createTemp('latentspace_t11_');
    final workspaceDir = Directory('${tempRoot.path}/workspace')..createSync();
    snapshotDir = Directory('${tempRoot.path}/snapshots')..createSync();
    fileSystem = await TempDirectoryFileSystem.open(workspaceDir);
    storage = await DirectorySnapshotStorage.open(snapshotDir);
    snapshots = FileSnapshotService(
      fileSystem: fileSystem,
      storage: storage,
      dao: database.fileSnapshotDao,
    );
    final workspaceRow = await WorkspaceRepository(database.workspaceDao)
        .add(name: 'Test Workspace', rootUri: workspaceDir.path);
    workspaceId = workspaceRow.id;
    filesystemActions = FilesystemActionJournal(
      fileSystem: fileSystem,
      snapshots: snapshots,
      journal: database.domainActionJournalDao,
      workspaceId: workspaceId,
    );
    taskRepo = AgentTaskRepository(database.agentTaskDao);
    eventRepo = AgentEventRepository(database.agentEventDao);
    settingsRepo = SettingsRepository(database.settingsDao);
    notes = NotesService(
      database.notesDao,
      journal: database.domainActionJournalDao,
    );
    conversations = ConversationManager(database.conversationDao);
    conversation = await conversations.createConversation();
    userMessage = await conversations.saveUserMessage(
      conversation.id,
      'Do the thing',
    );
    assistantMessage = await conversations.startAssistantMessage(
      conversation.id,
    );
    workspace = AgentWorkspace(
      workspaceId: workspaceId,
      label: 'Test Workspace',
      rootPath: workspaceDir.path,
      fileSystem: fileSystem,
      snapshots: snapshots,
      filesystemActions: filesystemActions,
      taskCloseout: TaskCloseout(
        journal: database.domainActionJournalDao,
        snapshots: database.fileSnapshotDao,
        storage: storage,
        tasks: database.agentTaskDao,
      ),
    );
    // Auto-approve every risk level so tools execute without prompts.
    await settingsRepo.setString(
      PermissionPromptMode.settingKey,
      PermissionPromptMode.neverAsk,
    );
  });

  tearDown(() async {
    await database.close();
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  AgentRunner buildRunner(InferenceEngine engine) {
    return AgentRunner(
      inferenceCoordinator: readyInferenceCoordinator(engine),
      toolRegistry: createAgentToolRegistry(
        domainTools: createNotesTools(notes),
      ),
      taskRepository: taskRepo,
      eventRepository: eventRepo,
      toolCallDao: database.agentToolCallDao,
      settingsRepository: settingsRepo,
    );
  }

  CancelledInteractionCleanup buildCleanup() {
    return CancelledInteractionCleanup(
      tasks: database.agentTaskDao,
      messages: database.conversationDao,
      journal: database.domainActionJournalDao,
      snapshots: database.fileSnapshotDao,
      toolCalls: database.agentToolCallDao,
      reversal: JournalReversalService(
        journal: database.domainActionJournalDao,
        reports: database.reversalFailureReportDao,
        handlers: ReversalHandlerRegistry([
          NotesReversalHandler(notes),
          FilesystemReversalHandler(
            fileSystem: fileSystem,
            snapshots: snapshots,
            workspaceId: workspaceId,
          ),
        ]),
      ),
    );
  }

  Future<CancellationCleanupHandle> loadCleanup() async {
    return (cleanup: buildCleanup(), snapshotStorage: storage);
  }

  AgentCoordinator buildCoordinator(
    AgentRunner runner, {
    required Future<CancellationCleanupHandle> Function() cleanupLoader,
  }) {
    return AgentCoordinator(
      runner: runner,
      workspaceLoader: () async => workspace,
      cleanupLoader: cleanupLoader,
    );
  }

  Future<AgentRunResult> runTask(
    AgentCoordinator coordinator, {
    bool enableFilesystem = false,
  }) {
    return coordinator.runTask(
      userRequest: 'Do the thing',
      conversationId: conversation.id,
      userMessageId: userMessage.id,
      assistantMessageId: assistantMessage.id,
      enableFilesystem: enableFilesystem,
      onUnderstandingConfirmation: (_) async =>
          const UnderstandingDecision.approve(),
    );
  }

  test('reverses a completed Note action when the run is cancelled', () async {
    late AgentRunner runner;
    final engine = _ScriptedInferenceEngine([
      (_) => _emitText(
        '{"understanding":"Create a note","proposed_actions":["Create a note"]}',
      ),
      (_) => _emitText(
        '{"type":"tool_call","tool":"create_note",'
        '"arguments":{"content":"remember me"}}',
      ),
      (_) {
        unawaited(runner.cancelActiveTask());
        return _emitText('{"type":"final_answer","answer":"too late"}');
      },
    ]);
    runner = buildRunner(engine);
    final coordinator = buildCoordinator(runner, cleanupLoader: loadCleanup);

    final result = await runTask(coordinator);

    expect(result.status, AgentTaskStatus.cancelled);
    final cleanup = result.cancellationCleanup;
    expect(cleanup, isNotNull);
    expect(cleanup!.status, CancellationCleanupStatus.cleaned);
    expect(cleanup.reversal.reversed, 1);
    expect(cleanup.removedMessages, 2);
    expect(await database.notesDao.getActiveNotes(), isEmpty);
    expect(await database.agentTaskDao.findById(result.taskId), isNull);
    expect(
      await database.conversationDao.findMessageById(assistantMessage.id),
      isNull,
    );
    expect(
      await database.conversationDao.findMessageById(userMessage.id),
      isNull,
    );
  });

  test(
    'discards filesystem snapshots when a filesystem run is cancelled',
    () async {
      await fileSystem.writeText('a.txt', 'old');
      late AgentRunner runner;
      final engine = _ScriptedInferenceEngine([
        (_) => _emitText(
          '{"understanding":"Edit a file","proposed_actions":["Edit a.txt"]}',
        ),
        (_) => _emitText(
          '{"type":"tool_call","tool":"edit_file",'
          '"arguments":{"path":"a.txt","old_text":"old","new_text":"new"}}',
        ),
        (_) {
          unawaited(runner.cancelActiveTask());
          return _emitText('{"type":"final_answer","answer":"too late"}');
        },
      ]);
      runner = buildRunner(engine);
      final coordinator = buildCoordinator(runner, cleanupLoader: loadCleanup);

      final result = await runTask(coordinator, enableFilesystem: true);

      expect(result.status, AgentTaskStatus.cancelled);
      final cleanup = result.cancellationCleanup;
      expect(cleanup, isNotNull);
      expect(cleanup!.status, CancellationCleanupStatus.cleaned);
      expect(cleanup.reversal.reversed, 1);
      expect(cleanup.discardedSnapshotFiles, 1);
      expect(cleanup.removedSnapshotRows, 1);
      expect(await fileSystem.readText('a.txt'), 'old');
      expect(snapshotDir.listSync(recursive: true).whereType<File>(), isEmpty);
    },
  );

  test('does not load cleanup for a completed run', () async {
    var cleanupCalls = 0;
    final engine = _ScriptedInferenceEngine([
      (_) => _emitText('{"understanding":"Look","proposed_actions":["Look"]}'),
      (_) =>
          _emitText('{"type":"tool_call","tool":"list_notes","arguments":{}}'),
      (_) => _emitText('{"type":"final_answer","answer":"Done"}'),
    ]);
    final runner = buildRunner(engine);
    final coordinator = buildCoordinator(
      runner,
      cleanupLoader: () async {
        cleanupCalls++;
        return loadCleanup();
      },
    );

    final result = await runTask(coordinator);

    expect(result.status, AgentTaskStatus.completed);
    expect(result.cancellationCleanup, isNull);
    expect(cleanupCalls, 0);
    expect(
      (await taskRepo.findById(result.taskId))?.status,
      AgentTaskStatus.completed,
    );
  });

  test('does not load cleanup for a failed run', () async {
    var cleanupCalls = 0;
    final engine = _ScriptedInferenceEngine([
      (_) =>
          _emitText('{"understanding":"Answer","proposed_actions":["Answer"]}'),
      (_) => throw const InferenceEngineException(
        code: 'ENGINE_FAILED',
        message: 'engine failed',
      ),
    ]);
    final runner = buildRunner(engine);
    final coordinator = buildCoordinator(
      runner,
      cleanupLoader: () async {
        cleanupCalls++;
        return loadCleanup();
      },
    );

    final result = await runTask(coordinator);

    expect(result.status, AgentTaskStatus.failed);
    expect(result.cancellationCleanup, isNull);
    expect(cleanupCalls, 0);
  });

  test('keeps the cancelled result when cleanup cannot be loaded', () async {
    late AgentRunner runner;
    final engine = _ScriptedInferenceEngine([
      (_) =>
          _emitText('{"understanding":"Answer","proposed_actions":["Answer"]}'),
      (_) {
        unawaited(runner.cancelActiveTask());
        return _emitText('{"type":"final_answer","answer":"too late"}');
      },
    ]);
    runner = buildRunner(engine);
    var loaderCalls = 0;
    final coordinator = buildCoordinator(
      runner,
      cleanupLoader: () async {
        loaderCalls++;
        throw StateError('workspace unavailable');
      },
    );

    final result = await runTask(coordinator);

    expect(result.status, AgentTaskStatus.cancelled);
    expect(result.cancellationCleanup, isNull);
    expect(loaderCalls, 1);
    expect(await taskRepo.findById(result.taskId), isNotNull);
    expect(
      await database.conversationDao.findMessageById(assistantMessage.id),
      isNotNull,
    );
  });

  test('attaches a preserved result and keeps the task', () async {
    late AgentRunner runner;
    final engine = _ScriptedInferenceEngine([
      (_) =>
          _emitText('{"understanding":"Answer","proposed_actions":["Answer"]}'),
      (_) async* {
        final taskId = runner.activeTaskId!;
        await database.domainActionJournalDao.insertEntry(
          journalEntry(
            id: 'entry-1',
            taskId: taskId,
            domain: 'test',
            status: JournalEntryStatus.reversing,
          ),
        );
        await runner.cancelActiveTask();
        yield '{"type":"final_answer","answer":"too late"}';
      },
    ]);
    runner = buildRunner(engine);
    final coordinator = buildCoordinator(runner, cleanupLoader: loadCleanup);

    final result = await runTask(coordinator);

    expect(result.status, AgentTaskStatus.cancelled);
    final cleanup = result.cancellationCleanup;
    expect(cleanup, isNotNull);
    expect(cleanup!.status, CancellationCleanupStatus.preservedForRecovery);
    expect(cleanup.preservedJournalEntries, 1);
    expect(await taskRepo.findById(result.taskId), isNotNull);
    expect(
      await database.conversationDao.findMessageById(assistantMessage.id),
      isNotNull,
    );
  });
}
