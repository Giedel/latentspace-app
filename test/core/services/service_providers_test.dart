import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/tool_executor.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_engine.dart';
import 'package:latentspace/core/cancellation/cancellation_cleanup_result.dart';
import 'package:latentspace/core/cancellation/cancellation_report_reader.dart';
import 'package:latentspace/core/cancellation/cancellation_report_reason.dart';
import 'package:latentspace/core/conversations/conversation_manager.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/data/domain_data_change.dart';
import 'package:latentspace/core/finance/finance_service.dart';
import 'package:latentspace/core/memory/memory_models.dart';
import 'package:latentspace/core/memory/memory_service.dart';
import 'package:latentspace/core/notes/notes_service.dart';
import 'package:latentspace/core/research/research_service.dart';
import 'package:latentspace/core/scheduling/scheduling_service.dart';
import 'package:latentspace/core/services/agent_workspace_providers.dart';
import 'package:latentspace/core/services/service_providers.dart';

import '../../helpers/test_database.dart';

/// Engine that is never used by these provider tests.
class _NoopInferenceEngine implements InferenceEngine {
  const _NoopInferenceEngine();

  @override
  Future<void> loadModel(String modelPath) async {}

  @override
  Stream<String> generate(String prompt) => const Stream<String>.empty();

  @override
  Future<void> cancel() async {}

  @override
  Future<void> dispose() async {}
}

void main() {
  late AppDatabase database;
  late ProviderContainer container;
  late Directory workspaceBase;

  setUp(() async {
    database = createTestDatabase();
    workspaceBase = await Directory.systemTemp.createTemp(
      'latentspace_providers_',
    );
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        agentWorkspaceBaseDirectoryProvider.overrideWith(
          (ref) async => workspaceBase,
        ),
        inferenceEngineProvider.overrideWithValue(const _NoopInferenceEngine()),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await database.close();
    if (await workspaceBase.exists()) {
      await workspaceBase.delete(recursive: true);
    }
  });

  /// Persists one cancelled task with its linked conversation messages.
  Future<AgentTask> seedCancelledTask() async {
    final conversations = ConversationManager(database.conversationDao);
    final conversation = await conversations.createConversation();
    final userMessage = await conversations.saveUserMessage(
      conversation.id,
      'Do the thing',
    );
    final assistantMessage = await conversations.startAssistantMessage(
      conversation.id,
    );
    final tasks = AgentTaskRepository(database.agentTaskDao);
    final task = await tasks.create(
      userRequest: 'Do the thing',
      conversationId: conversation.id,
      userMessageId: userMessage.id,
      assistantMessageId: assistantMessage.id,
    );
    await tasks.markCancelled(task.id);
    return task;
  }

  test('notes DAO provider uses the shared database', () {
    expect(container.read(notesDaoProvider), same(database.notesDao));
  });

  test('notes service persists through the shared database', () async {
    final service = container.read(notesServiceProvider);

    expect(service, isA<NotesService>());
    final note = await service.createNote(title: 'Title', content: 'Body');
    expect(await database.notesDao.findById(note.id), isNotNull);
  });

  test('committed notes mutations publish one domain change', () async {
    final changes = container.read(domainDataChangeNotifierProvider.notifier);
    final received = <DomainDataChange>[];
    final subscription = changes.stream.listen(received.add);
    addTearDown(subscription.cancel);

    await container
        .read(notesServiceProvider)
        .createNote(title: 'Title', content: 'Body');
    await pumpEventQueue();

    expect(received, hasLength(1));
    expect(received.single.category, DomainDataCategory.notes);
    expect(received.single.operation, DomainDataOperation.create);
  });

  test('failed notes mutations publish no domain change', () async {
    final changes = container.read(domainDataChangeNotifierProvider.notifier);
    final received = <DomainDataChange>[];
    final subscription = changes.stream.listen(received.add);
    addTearDown(subscription.cancel);

    await expectLater(
      container
          .read(notesServiceProvider)
          .updateNote('missing-note', content: 'New body'),
      throwsStateError,
    );
    await pumpEventQueue();

    expect(received, isEmpty);
  });

  test('committed finance mutations publish one finance change', () async {
    final changes = container.read(domainDataChangeNotifierProvider.notifier);
    final received = <DomainDataChange>[];
    final subscription = changes.stream.listen(received.add);
    addTearDown(subscription.cancel);

    await container
        .read(financeServiceProvider)
        .createCategory(name: 'Test category', kind: 'expense');
    await pumpEventQueue();

    expect(received, hasLength(1));
    expect(received.single.category, DomainDataCategory.finance);
  });

  test('committed scheduling mutations publish one planner change', () async {
    final changes = container.read(domainDataChangeNotifierProvider.notifier);
    final received = <DomainDataChange>[];
    final subscription = changes.stream.listen(received.add);
    addTearDown(subscription.cancel);

    await container
        .read(schedulingServiceProvider)
        .createTodo(title: 'Test todo');
    await pumpEventQueue();

    expect(received, hasLength(1));
    expect(received.single.category, DomainDataCategory.planner);
  });

  test('committed memory mutations publish one memory change', () async {
    final changes = container.read(domainDataChangeNotifierProvider.notifier);
    final received = <DomainDataChange>[];
    final subscription = changes.stream.listen(received.add);
    addTearDown(subscription.cancel);

    await container
        .read(memoryServiceProvider)
        .contribute(
          MemoryContribution(
            value: 'Prefers concise summaries',
            kind: MemoryKind.preference,
            origin: MemoryOrigin.user,
            sensitivity: MemorySensitivity.normal,
            source: const MemorySource(
              type: MemorySourceType.user,
              label: 'User',
            ),
          ),
        );
    await pumpEventQueue();

    expect(received, hasLength(1));
    expect(received.single.category, DomainDataCategory.memory);
  });

  test('finance service persists through the shared database', () async {
    final service = container.read(financeServiceProvider);

    expect(service, isA<FinanceService>());
    final category = await service.createCategory(
      name: 'Test category',
      kind: 'expense',
    );
    expect(await database.financeCategoryDao.findById(category.id), isNotNull);
  });

  test('registry contains filesystem and all Notes tools', () {
    final tools = container.read(toolRegistryProvider).all;
    final byName = {for (final tool in tools) tool.name: tool};

    expect(
      byName.keys,
      containsAll([
        'read_file',
        'create_file',
        'list_notes',
        'search_notes',
        'read_note',
        'create_note',
        'update_note',
        'delete_note',
      ]),
    );
    for (final name in ['list_notes', 'search_notes', 'read_note']) {
      expect(byName[name]!.risk, ToolRisk.safe, reason: name);
    }
    for (final name in ['create_note', 'update_note', 'delete_note']) {
      expect(byName[name]!.risk, ToolRisk.destructive, reason: name);
    }
  });

  test('Notes tools remain available without a filesystem', () {
    final available = container
        .read(toolRegistryProvider)
        .availableIn(const ToolEnvironment())
        .all
        .map((tool) => tool.name);

    expect(
      available,
      containsAll([
        'list_notes',
        'search_notes',
        'read_note',
        'create_note',
        'update_note',
        'delete_note',
      ]),
    );
    expect(available, isNot(contains('read_file')));
  });

  test('registry contains the research tools as external tools', () {
    final byName = {
      for (final tool in container.read(toolRegistryProvider).all)
        tool.name: tool,
    };

    expect(byName, contains('web_search'));
    expect(byName, contains('read_webpage'));
    expect(byName['web_search']!.risk, ToolRisk.external);
    expect(byName['read_webpage']!.risk, ToolRisk.external);
  });

  test('research service composes a search provider and a source reader', () {
    final service = container.read(researchServiceProvider);

    expect(service, isA<ResearchService>());
  });

  group('cancellation cleanup providers', () {
    test('cleans a cancelled task and reverses Notes actions', () async {
      final task = await seedCancelledTask();
      final note = await container
          .read(notesServiceProvider)
          .createNote(
            content: 'remember me',
            journal: JournalContext(taskId: task.id),
          );

      final ready = await container.read(cancellationCleanupProvider.future);
      final result = await ready.cleanup.cleanUp(
        taskId: task.id,
        snapshotStorage: ready.snapshotStorage,
      );

      expect(result.status, CancellationCleanupStatus.cleaned);
      expect(result.reversal.reversed, 1);
      expect(await database.notesDao.findById(note.id), isNull);
      expect(await database.agentTaskDao.findById(task.id), isNull);
    });

    test('writes a durable report for a skipped reversal', () async {
      final task = await seedCancelledTask();
      final notes = container.read(notesServiceProvider);
      final note = await notes.createNote(
        content: 'original',
        journal: JournalContext(taskId: task.id),
      );
      await notes.updateNote(note.id, content: 'user change');

      final ready = await container.read(cancellationCleanupProvider.future);
      final result = await ready.cleanup.cleanUp(
        taskId: task.id,
        snapshotStorage: ready.snapshotStorage,
      );

      expect(result.status, CancellationCleanupStatus.cleaned);
      expect(result.reversal.skipped, 1);
      expect(
        (await database.notesDao.findById(note.id))?.content,
        'user change',
      );
      expect(
        await database.reversalFailureReportDao.getForTask(task.id),
        hasLength(1),
      );
    });

    test('reverses filesystem actions and discards snapshots', () async {
      final task = await seedCancelledTask();
      final workspace = await container.read(agentWorkspaceProvider.future);
      await workspace.fileSystem.writeText('a.txt', 'old');
      await ToolExecutor(registry: container.read(toolRegistryProvider))
          .execute(
            toolName: 'edit_file',
            arguments: {'path': 'a.txt', 'old_text': 'old', 'new_text': 'new'},
            context: ToolContext(
              fileSystem: workspace.fileSystem,
              snapshots: workspace.snapshots,
              filesystemActions: workspace.filesystemActions,
              taskId: task.id,
              workspaceId: workspace.workspaceId,
            ),
            approvalState: ApprovalState.approved,
          );
      expect(await workspace.fileSystem.readText('a.txt'), 'new');
      final snapshots = await database.fileSnapshotDao.getForTask(task.id);
      expect(snapshots, isNotEmpty);

      final ready = await container.read(cancellationCleanupProvider.future);
      final result = await ready.cleanup.cleanUp(
        taskId: task.id,
        snapshotStorage: ready.snapshotStorage,
      );

      expect(result.status, CancellationCleanupStatus.cleaned);
      expect(result.reversal.reversed, 1);
      expect(await workspace.fileSystem.readText('a.txt'), 'old');
      for (final snapshot in snapshots) {
        expect(
          await ready.snapshotStorage.exists(snapshot.snapshotPath),
          isFalse,
        );
      }
    });

    test('the agent coordinator is wired with the cleanup loader', () {
      expect(container.read(agentCoordinatorProvider).cleanupLoader, isNotNull);
    });

    test('the report reader is wired to the shared database', () async {
      final task = await seedCancelledTask();
      await database.reversalFailureReportDao.insertReport(
        ReversalFailureReportsCompanion.insert(
          id: 'report-1',
          taskId: task.id,
          domain: 'notes',
          action: 'update',
          targetId: 'secret-target-id',
          outcome: 'skipped',
          reasonCode: 'state_changed',
          safeMessage: 'The note changed after the task, so it was kept.',
          createdAt: DateTime.utc(2026, 1, 1),
        ),
      );

      final reader = container.read(cancellationReportReaderProvider);
      expect(reader, isA<DurableCancellationReportReader>());
      final reasons = await reader.readForTask(task.id);

      expect(reasons, hasLength(1));
      expect(
        reasons.single.message,
        'The note changed after the task, so it was kept.',
      );
      expect(reasons.single.outcome, CancellationReportReasonOutcome.skipped);
    });
  });
}
