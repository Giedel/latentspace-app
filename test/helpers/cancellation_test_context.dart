import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/filesystem_tools.dart';
import 'package:latentspace/core/ai/agent/tools/tool_executor.dart';
import 'package:latentspace/core/cancellation/cancelled_interaction_cleanup.dart';
import 'package:latentspace/core/conversations/conversation_manager.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/daos/agent_task_dao.dart';
import 'package:latentspace/core/database/daos/domain_action_journal_dao.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/workspace_repository.dart';
import 'package:latentspace/core/filesystem/file_snapshot_service.dart';
import 'package:latentspace/core/filesystem/filesystem_action_journal.dart';
import 'package:latentspace/core/filesystem/filesystem_reversal_handler.dart';
import 'package:latentspace/core/filesystem/snapshot_storage.dart';
import 'package:latentspace/core/filesystem/temp_directory_file_system.dart';
import 'package:latentspace/core/notes/notes_reversal_handler.dart';
import 'package:latentspace/core/notes/notes_service.dart';
import 'package:latentspace/core/reversal/journal_reversal_service.dart';
import 'package:latentspace/core/reversal/reversal_handler_registry.dart';
import 'package:latentspace/core/reversal/reversal_service.dart';

import 'test_database.dart';

/// Real database, workspace, conversation, task, and reversal wiring for
/// cancelled-interaction cleanup tests.
class CancellationTestContext {
  CancellationTestContext._({
    required this.database,
    required this.root,
    required this.snapshotDirectory,
    required this.fileSystem,
    required this.storage,
    required this.snapshots,
    required this.filesystemActions,
    required this.notes,
    required this.reversal,
    required this.cleanup,
    required this.conversations,
    required this.tasks,
    required this.workspaceId,
    required this.conversation,
    required this.userMessage,
    required this.assistantMessage,
    required this.task,
    required this.toolExecutor,
    required this.toolContext,
  });

  final AppDatabase database;
  final Directory root;
  final Directory snapshotDirectory;
  final TempDirectoryFileSystem fileSystem;
  final SnapshotStorage storage;
  final FileSnapshotService snapshots;
  final FilesystemActionJournal filesystemActions;
  final NotesService notes;
  final JournalReversalService reversal;
  final CancelledInteractionCleanup cleanup;
  final ConversationManager conversations;
  final AgentTaskRepository tasks;
  final String workspaceId;
  final Conversation conversation;
  final ConversationMessage userMessage;
  final ConversationMessage assistantMessage;
  final AgentTask task;
  final ToolExecutor toolExecutor;
  final ToolContext toolContext;

  static Future<CancellationTestContext> create() async {
    final database = createTestDatabase();
    final root = await Directory.systemTemp.createTemp('latentspace_cleanup_');
    final snapshotDirectory = await Directory.systemTemp.createTemp(
      'latentspace_cleanup_snap_',
    );
    final fileSystem = await TempDirectoryFileSystem.open(root);
    final storage = await DirectorySnapshotStorage.open(snapshotDirectory);
    final snapshots = FileSnapshotService(
      fileSystem: fileSystem,
      storage: storage,
      dao: database.fileSnapshotDao,
    );
    final workspace = await WorkspaceRepository(database.workspaceDao)
        .add(name: 'Workspace', rootUri: 'content://tree/workspace');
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
    final filesystemActions = FilesystemActionJournal(
      fileSystem: fileSystem,
      snapshots: snapshots,
      journal: database.domainActionJournalDao,
      workspaceId: workspace.id,
    );
    final notes = NotesService(
      database.notesDao,
      journal: database.domainActionJournalDao,
    );
    final reversal = JournalReversalService(
      journal: database.domainActionJournalDao,
      reports: database.reversalFailureReportDao,
      handlers: ReversalHandlerRegistry([
        NotesReversalHandler(notes),
        FilesystemReversalHandler(
          fileSystem: fileSystem,
          snapshots: snapshots,
          workspaceId: workspace.id,
        ),
      ]),
    );
    final toolExecutor = ToolExecutor(registry: createFilesystemToolRegistry());
    final toolContext = ToolContext(
      fileSystem: fileSystem,
      snapshots: snapshots,
      filesystemActions: filesystemActions,
      taskId: task.id,
      workspaceId: workspace.id,
    );

    return CancellationTestContext._(
      database: database,
      root: root,
      snapshotDirectory: snapshotDirectory,
      fileSystem: fileSystem,
      storage: storage,
      snapshots: snapshots,
      filesystemActions: filesystemActions,
      notes: notes,
      reversal: reversal,
      cleanup: buildCleanup(database: database, reversal: reversal),
      conversations: conversations,
      tasks: tasks,
      workspaceId: workspace.id,
      conversation: conversation,
      userMessage: userMessage,
      assistantMessage: assistantMessage,
      task: task,
      toolExecutor: toolExecutor,
      toolContext: toolContext,
    );
  }

  static CancelledInteractionCleanup buildCleanup({
    required AppDatabase database,
    required ReversalService reversal,
    AgentTaskDao? tasks,
  }) {
    return CancelledInteractionCleanup(
      tasks: tasks ?? database.agentTaskDao,
      messages: database.conversationDao,
      journal: database.domainActionJournalDao,
      snapshots: database.fileSnapshotDao,
      reversal: reversal,
      toolCalls: database.agentToolCallDao,
    );
  }

  Future<void> runFilesystemTool(
    String toolName,
    Map<String, Object?> arguments,
  ) async {
    await toolExecutor.execute(
      toolName: toolName,
      arguments: arguments,
      context: toolContext,
      approvalState: ApprovalState.approved,
    );
  }

  Future<void> markCancelled({String? taskId}) async {
    final didCancel = await tasks.markCancelled(taskId ?? task.id);
    if (!didCancel) {
      throw StateError('Could not cancel task ${taskId ?? task.id}');
    }
  }

  Future<AgentTask> createTask({
    String? userRequest,
    String? conversationId,
    String? userMessageId,
    String? assistantMessageId,
  }) {
    return tasks.create(
      userRequest: userRequest ?? 'Another task',
      conversationId: conversationId,
      userMessageId: userMessageId,
      assistantMessageId: assistantMessageId,
    );
  }

  Future<void> dispose() async {
    await database.close();
    for (final directory in [root, snapshotDirectory]) {
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    }
  }
}

/// Counts reversal passes while delegating to the real service.
class CountingReversalService implements ReversalService {
  CountingReversalService(this._inner);

  final ReversalService _inner;
  int calls = 0;

  @override
  Future<ReversalSummary> reverseTaskActions({
    required String taskId,
    String? conversationId,
  }) {
    calls++;
    return _inner.reverseTaskActions(
      taskId: taskId,
      conversationId: conversationId,
    );
  }
}

/// Pauses one reversal pass until the test releases it.
class GatedReversalService implements ReversalService {
  GatedReversalService(this._inner);

  final ReversalService _inner;
  final Completer<void> started = Completer<void>();
  final Completer<void> _release = Completer<void>();

  void release() {
    if (!_release.isCompleted) _release.complete();
  }

  @override
  Future<ReversalSummary> reverseTaskActions({
    required String taskId,
    String? conversationId,
  }) async {
    if (!started.isCompleted) started.complete();
    await _release.future;
    return _inner.reverseTaskActions(
      taskId: taskId,
      conversationId: conversationId,
    );
  }
}

/// Storage that counts how many snapshot files it actually removed.
class CountingStorage implements SnapshotStorage {
  CountingStorage(this._inner);

  final SnapshotStorage _inner;
  int deleteCalls = 0;
  int actualDeletes = 0;

  @override
  Future<bool> exists(String locator) => _inner.exists(locator);

  @override
  Future<void> delete(String locator) async {
    deleteCalls++;
    if (await _inner.exists(locator)) {
      actualDeletes++;
      await _inner.delete(locator);
    }
  }

  @override
  Future<Uint8List> load(String locator) => _inner.load(locator);

  @override
  Future<String> save(String snapshotId, List<int> bytes) =>
      _inner.save(snapshotId, bytes);
}

/// Storage whose delete fails from [failAfter] successful deletes onward.
class FailingStorage implements SnapshotStorage {
  FailingStorage(this._inner, {this.failAfter = 0});

  final SnapshotStorage _inner;
  final int failAfter;
  int deleteAttempts = 0;

  @override
  Future<bool> exists(String locator) => _inner.exists(locator);

  @override
  Future<void> delete(String locator) async {
    final attempt = deleteAttempts++;
    if (attempt >= failAfter) {
      throw const SnapshotStorageException('simulated delete failure');
    }
    await _inner.delete(locator);
  }

  @override
  Future<Uint8List> load(String locator) => _inner.load(locator);

  @override
  Future<String> save(String snapshotId, List<int> bytes) =>
      _inner.save(snapshotId, bytes);
}

/// Fails task deletion so the final transaction must roll back.
class FailingDeleteTaskDao extends AgentTaskDao {
  FailingDeleteTaskDao(super.db);

  @override
  Future<int> deleteTask(String id) async {
    throw StateError('simulated task deletion failure');
  }
}

/// Resolves and deletes one journal entry without using a handler.
///
/// Used to simulate an entry resolved by an earlier pass whose recorded
/// metadata can no longer be parsed.
class EntryDeletingReversalService implements ReversalService {
  EntryDeletingReversalService(this._journal, this._entryId);

  final DomainActionJournalDao _journal;
  final String _entryId;

  @override
  Future<ReversalSummary> reverseTaskActions({
    required String taskId,
    String? conversationId,
  }) async {
    await _journal.updateStatus(
      _entryId,
      status: JournalEntryStatus.skipped,
      resolvedAt: DateTime.now(),
    );
    await _journal.deleteEntry(_entryId);
    return const ReversalSummary(skipped: 1);
  }
}

/// Storage whose delete reports success without removing anything.
class StubbornStorage implements SnapshotStorage {
  StubbornStorage(this._inner);

  final SnapshotStorage _inner;

  @override
  Future<bool> exists(String locator) => _inner.exists(locator);

  @override
  Future<void> delete(String locator) async {}

  @override
  Future<Uint8List> load(String locator) => _inner.load(locator);

  @override
  Future<String> save(String snapshotId, List<int> bytes) =>
      _inner.save(snapshotId, bytes);
}

/// Storage that runs a one-time callback when its first existence check runs.
class InjectingStorage implements SnapshotStorage {
  InjectingStorage(this._inner, this._onFirstExists);

  final SnapshotStorage _inner;
  final Future<void> Function() _onFirstExists;
  bool _injected = false;

  @override
  Future<bool> exists(String locator) async {
    if (!_injected) {
      _injected = true;
      await _onFirstExists();
    }
    return _inner.exists(locator);
  }

  @override
  Future<void> delete(String locator) => _inner.delete(locator);

  @override
  Future<Uint8List> load(String locator) => _inner.load(locator);

  @override
  Future<String> save(String snapshotId, List<int> bytes) =>
      _inner.save(snapshotId, bytes);
}
