import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_conversation.dart';
import 'package:latentspace/core/ai/agent/agent_coordinator.dart';
import 'package:latentspace/core/ai/agent/agent_runner_models.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_turn.dart';
import 'package:latentspace/core/cancellation/cancellation_cleanup_result.dart';
import 'package:latentspace/core/cancellation/cancellation_report_reader.dart';
import 'package:latentspace/core/cancellation/cancellation_report_reason.dart';
import 'package:latentspace/core/conversations/conversation_manager.dart';
import 'package:latentspace/core/conversations/conversation_status.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/reversal/reversal_service.dart';
import 'package:latentspace/core/services/agent_workspace.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/agent/models/agent_task_session_state.dart';
import 'package:latentspace/features/chat/controllers/chat_controller.dart';

import '../../helpers/ready_inference.dart';
import '../../helpers/scripted_steps.dart';
import '../../helpers/test_database.dart';

/// Engine that asks for a tool each time, so every message starts a task.
class _TaskEngine with TextTurns {
  @override
  Future<void> loadModel(String modelPath) async {}

  @override
  Stream<String> generate(String prompt) => const Stream<String>.empty();

  @override
  Stream<InferenceTurnEvent> generateTurn(InferenceTurnRequest request) =>
      Stream.value(
        const InferenceToolCallsRequested([
          InferenceToolCall(
            name: 'inspectDomain',
            arguments: {'domain': 'notes', 'action': 'add'},
          ),
        ]),
      );

  @override
  Future<void> cancel() async {}

  @override
  Future<void> dispose() async {}
}

/// Records every finalization attempt before delegating to the real manager.
class _RecordingConversationManager extends ConversationManager {
  _RecordingConversationManager(AppDatabase database)
    : super(database.conversationDao);

  final List<String> attempts = [];
  final List<String> contents = [];

  @override
  Future<void> completeAssistantMessage(
    String messageId, {
    required String content,
  }) {
    attempts.add('complete');
    contents.add(content);
    return super.completeAssistantMessage(messageId, content: content);
  }

  @override
  Future<void> cancelAssistantMessage(
    String messageId, {
    required String content,
  }) {
    attempts.add('cancel');
    contents.add(content);
    return super.cancelAssistantMessage(messageId, content: content);
  }

  @override
  Future<void> failAssistantMessage(
    String messageId, {
    required String content,
  }) {
    attempts.add('fail');
    contents.add(content);
    return super.failAssistantMessage(messageId, content: content);
  }
}

/// Reader that can be configured, gated, or made to fail per test.
class _ConfigurableReportReader implements CancellationReportReader {
  List<CancellationReportReason> reasons = const [];
  Object? error;
  Completer<void>? started;
  Completer<void>? release;
  CancellationReportReader? delegate;
  int calls = 0;

  @override
  Future<List<CancellationReportReason>> readForTask(String taskId) async {
    calls++;
    final gate = release;
    if (gate != null) {
      if (started != null && !started!.isCompleted) started!.complete();
      await gate.future;
    }
    if (error != null) throw error!;
    if (delegate != null) return delegate!.readForTask(taskId);
    return reasons;
  }
}

/// Returns a scripted result instead of running the agent loop.
class _StubCoordinator extends AgentCoordinator {
  _StubCoordinator({required super.runner, required this.result})
    : super(workspaceLoader: _unusedWorkspace);

  AgentRunResult result;
  Future<void> Function(String? assistantMessageId)? onRun;
  int runs = 0;

  static Future<AgentWorkspace> _unusedWorkspace() {
    throw UnimplementedError('The stub never loads a workspace');
  }

  @override
  Future<AgentRunResult> runTask({
    required String userRequest,
    String? conversationId,
    String? title,
    String? userMessageId,
    String? assistantMessageId,
    required AgentConversation conversation,
    bool enableFilesystem = false,
    ToolPermissionHandler? onPermissionRequest,
    ToolPermissionDecisionHandler? onPermissionDecision,
    void Function(String taskId)? onTaskCreated,
  }) async {
    runs++;
    conversation.onActivity?.call('inspectDomain', null);
    await onRun?.call(assistantMessageId);
    return result;
  }
}

void main() {
  late AppDatabase database;
  late _RecordingConversationManager manager;
  late _ConfigurableReportReader reader;
  late _StubCoordinator stub;
  late ProviderContainer container;
  var containerDisposed = false;

  setUp(() {
    containerDisposed = false;
    database = createTestDatabase();
    manager = _RecordingConversationManager(database);
    reader = _ConfigurableReportReader();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        inferenceCoordinatorProvider.overrideWithValue(
          readyInferenceCoordinator(_TaskEngine()),
        ),
        conversationManagerProvider.overrideWithValue(manager),
        cancellationReportReaderProvider.overrideWithValue(reader),
        agentCoordinatorProvider.overrideWith((ref) => stub),
      ],
    );
    stub = _StubCoordinator(
      runner: container.read(agentRunnerProvider),
      result: const AgentRunResult(
        taskId: 'unused',
        status: AgentTaskStatus.completed,
      ),
    );
  });

  tearDown(() async {
    if (!containerDisposed) container.dispose();
    await database.close();
  });

  CancellationCleanupResult cleanup({
    required CancellationCleanupStatus status,
    int reversed = 0,
    int skipped = 0,
    int failed = 0,
    int unresolved = 0,
    String? detail,
  }) {
    return CancellationCleanupResult(
      taskId: 'task-1',
      status: status,
      reversal: ReversalSummary(
        reversed: reversed,
        skipped: skipped,
        failed: failed,
        unresolved: unresolved,
      ),
      detail: detail,
    );
  }

  /// Sends a message and waits until its task has ended.
  Future<void> send(String text) async {
    await container.read(chatControllerProvider.notifier).sendMessage(text);
    while (!containerDisposed &&
        container.read(chatControllerProvider).isBusy) {
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
  }

  Future<void> runAgent(
    AgentRunResult result, {
    Future<void> Function(String? assistantMessageId)? onRun,
  }) async {
    stub.result = result;
    stub.onRun = onRun;
    await send('Do the thing');
  }

  AgentSessionPhase phase() =>
      container.read(chatControllerProvider).agent.phase;

  AgentRunResult cancelled({
    String taskId = 'task-1',
    CancellationCleanupResult? cleanupResult,
  }) {
    return AgentRunResult(
      taskId: taskId,
      status: AgentTaskStatus.cancelled,
      cancellationCleanup: cleanupResult,
    );
  }

  test('skips finalization when cleanup removed the history', () async {
    await runAgent(
      cancelled(
        cleanupResult: cleanup(
          status: CancellationCleanupStatus.cleaned,
          reversed: 2,
        ),
      ),
      onRun: (assistantMessageId) async {
        if (assistantMessageId != null) {
          await database.conversationDao.deleteMessageById(assistantMessageId);
        }
      },
    );

    expect(phase(), AgentSessionPhase.cancelled);
    expect(manager.attempts, isEmpty);
    final report = container
        .read(chatControllerProvider)
        .agent
        .cancellationReport;
    expect(report, isNotNull);
    expect(report!.lines, ['2 actions were undone.']);
  });

  test('a cleaned report is temporary and leaves the state on reset', () async {
    await runAgent(
      cancelled(
        cleanupResult: cleanup(
          status: CancellationCleanupStatus.cleaned,
          reversed: 1,
        ),
      ),
      onRun: (assistantMessageId) async {
        if (assistantMessageId != null) {
          await database.conversationDao.deleteMessageById(assistantMessageId);
        }
      },
    );

    final controller = container.read(chatControllerProvider.notifier);
    expect(
      container.read(chatControllerProvider).agent.cancellationReport,
      isNotNull,
    );

    controller.startNewConversation();

    final state = container.read(chatControllerProvider);
    expect(state.agent.cancellationReport, isNull);
    expect(manager.attempts, isEmpty);
  });

  test('keeps finalization for alreadyCleaned', () async {
    reader.reasons = const [
      CancellationReportReason(
        outcome: CancellationReportReasonOutcome.failed,
        message: 'Some file changes could not be undone.',
      ),
    ];
    await runAgent(
      cancelled(
        cleanupResult: cleanup(
          status: CancellationCleanupStatus.alreadyCleaned,
        ),
      ),
    );

    expect(phase(), AgentSessionPhase.cancelled);
    expect(manager.attempts, ['cancel']);
    expect(manager.contents.single, contains('already removed'));
    final report = container
        .read(chatControllerProvider)
        .agent
        .cancellationReport!;
    expect(
      report.lines,
      isNot(contains('Some file changes could not be undone.')),
    );
    final conversationId = container
        .read(chatControllerProvider)
        .conversationId!;
    final messages = await database.conversationDao.getMessages(conversationId);
    expect(messages.last.status, ConversationMessageStatus.cancelled);
  });

  for (final status in const [
    CancellationCleanupStatus.preservedForRecovery,
    CancellationCleanupStatus.ownershipRejected,
    CancellationCleanupStatus.snapshotCleanupFailed,
    CancellationCleanupStatus.databaseCleanupFailed,
    CancellationCleanupStatus.notCancelled,
  ]) {
    test('keeps finalization for ${status.name}', () async {
      await runAgent(cancelled(cleanupResult: cleanup(status: status)));

      expect(phase(), AgentSessionPhase.cancelled);
      expect(manager.attempts, ['cancel']);
    });
  }

  test('keeps finalization when no cleanup result exists', () async {
    await runAgent(cancelled());

    expect(phase(), AgentSessionPhase.cancelled);
    expect(manager.attempts, ['cancel']);
    expect(manager.contents.single, contains('could not be confirmed'));
    expect(manager.contents.single.toLowerCase(), isNot(contains('kept')));
    expect(manager.contents.single.toLowerCase(), isNot(contains('undone')));
  });

  test('reports a cancellation before the task started', () async {
    await runAgent(
      const AgentRunResult(taskId: '', status: AgentTaskStatus.cancelled),
    );

    expect(phase(), AgentSessionPhase.cancelled);
    expect(
      manager.contents.single,
      'Task cancelled. The agent task did not start.',
    );
  });

  test('finalizes a preserved cancellation with counts and reasons', () async {
    reader.reasons = const [
      CancellationReportReason(
        outcome: CancellationReportReasonOutcome.skipped,
        message: 'The note changed after the task, so it was kept.',
      ),
    ];

    await runAgent(
      cancelled(
        cleanupResult: cleanup(
          status: CancellationCleanupStatus.preservedForRecovery,
          reversed: 1,
          skipped: 1,
          detail: 'blocking_journal_entries',
        ),
      ),
    );

    expect(manager.attempts, ['cancel']);
    expect(manager.contents.single, contains('1 action was undone.'));
    expect(manager.contents.single, contains('1 action was left as it was.'));
    expect(manager.contents.single, contains('kept for recovery'));
    expect(
      manager.contents.single,
      isNot(contains('The note changed after the task')),
      reason: 'Per-action reasons stay in the activity card',
    );
    final report = container
        .read(chatControllerProvider)
        .agent
        .cancellationReport!;
    expect(
      report.lines,
      contains('The note changed after the task, so it was kept.'),
    );
  });

  test('reads durable reasons even when the task row is gone', () async {
    await AgentTaskRepository(database.agentTaskDao)
        .create(userRequest: 'Doomed task', id: 'task-1');
    await database.reversalFailureReportDao.insertReport(
      ReversalFailureReportsCompanion.insert(
        id: 'report-1',
        taskId: 'task-1',
        domain: 'notes',
        action: 'update',
        targetId: 'secret-target-id',
        outcome: 'skipped',
        reasonCode: 'state_changed',
        safeMessage: 'The note changed after the task, so it was kept.',
        createdAt: DateTime.utc(2026, 1, 1),
      ),
    );
    reader.delegate = DurableCancellationReportReader(
      database.reversalFailureReportDao,
    );

    await runAgent(
      cancelled(
        cleanupResult: cleanup(
          status: CancellationCleanupStatus.preservedForRecovery,
          skipped: 1,
          detail: 'blocking_journal_entries',
        ),
      ),
      onRun: (_) async {
        await database.agentTaskDao.deleteTask('task-1');
      },
    );

    expect(await database.agentTaskDao.findById('task-1'), isNull);
    final report = container
        .read(chatControllerProvider)
        .agent
        .cancellationReport!;
    expect(
      report.lines,
      contains('The note changed after the task, so it was kept.'),
    );
    expect(report.lines.join(' '), isNot(contains('secret-target-id')));
    expect(manager.contents.single, contains('kept for recovery'));
  });

  test('falls back to counts when the report lookup fails', () async {
    reader.error = StateError('report lookup failed');

    await runAgent(
      cancelled(
        cleanupResult: cleanup(
          status: CancellationCleanupStatus.preservedForRecovery,
          failed: 1,
          detail: 'blocking_journal_entries',
        ),
      ),
    );

    expect(manager.attempts, ['cancel']);
    expect(manager.contents.single, contains('1 action could not be undone.'));
    expect(manager.contents.single, contains('kept for recovery'));
  });

  test('a second task cannot start while the report is prepared', () async {
    reader.started = Completer<void>();
    reader.release = Completer<void>();
    stub.result = cancelled(
      cleanupResult: cleanup(
        status: CancellationCleanupStatus.preservedForRecovery,
        skipped: 1,
      ),
    );

    final first = send('Do the thing');
    await reader.started!.future;

    await container
        .read(chatControllerProvider.notifier)
        .sendMessage('Second thing');

    expect(stub.runs, 1);
    expect(container.read(chatControllerProvider).isBusy, isTrue);

    reader.release!.complete();
    await first;

    expect(manager.attempts, ['cancel']);
  });

  test(
    'does not update state after disposal during report preparation',
    () async {
      reader.started = Completer<void>();
      reader.release = Completer<void>();
      stub.result = cancelled(
        cleanupResult: cleanup(
          status: CancellationCleanupStatus.preservedForRecovery,
        ),
      );

      final first = send('Do the thing');
      await reader.started!.future;
      final conversationId = container
          .read(chatControllerProvider)
          .conversationId!;

      container.dispose();
      containerDisposed = true;
      reader.release!.complete();
      await first;

      final messages = await database.conversationDao.getMessages(
        conversationId,
      );
      final assistant = messages.lastWhere(
        (message) => message.role == ConversationRole.assistant,
      );
      expect(assistant.status, ConversationMessageStatus.generating);
      expect(manager.attempts, isEmpty);
    },
  );

  test('two cancelled runs produce one finalization each', () async {
    await runAgent(
      cancelled(
        cleanupResult: cleanup(
          status: CancellationCleanupStatus.preservedForRecovery,
          skipped: 1,
          detail: 'blocking_journal_entries',
        ),
      ),
    );
    await runAgent(
      cancelled(
        cleanupResult: cleanup(
          status: CancellationCleanupStatus.preservedForRecovery,
          failed: 1,
          detail: 'blocking_journal_entries',
        ),
      ),
    );

    expect(manager.attempts, ['cancel', 'cancel']);
    expect(manager.contents.first, contains('left as it was'));
    expect(manager.contents.last, contains('could not be undone'));
    final report = container
        .read(chatControllerProvider)
        .agent
        .cancellationReport!;
    expect(report.lines.join(' '), isNot(contains('left as it was')));
  });

  test('a completed run clears the cancellation report', () async {
    await runAgent(
      cancelled(
        cleanupResult: cleanup(
          status: CancellationCleanupStatus.preservedForRecovery,
          skipped: 1,
          detail: 'blocking_journal_entries',
        ),
      ),
    );
    expect(
      container.read(chatControllerProvider).agent.cancellationReport,
      isNotNull,
    );

    await runAgent(
      const AgentRunResult(
        taskId: 'task-2',
        status: AgentTaskStatus.completed,
        finalAnswer: 'Done',
      ),
    );

    expect(manager.attempts, ['cancel', 'complete']);
    expect(
      container.read(chatControllerProvider).agent.cancellationReport,
      isNull,
    );
  });

  test('still completes the assistant message for a completed run', () async {
    await runAgent(
      const AgentRunResult(
        taskId: 'task-1',
        status: AgentTaskStatus.completed,
        finalAnswer: 'Done',
      ),
    );

    expect(phase(), AgentSessionPhase.completed);
    expect(manager.attempts, ['complete']);
    expect(
      container.read(chatControllerProvider).agent.cancellationReport,
      isNull,
    );
  });

  test('still fails the assistant message for a failed run', () async {
    await runAgent(
      const AgentRunResult(
        taskId: 'task-1',
        status: AgentTaskStatus.failed,
        errorDetails: 'boom',
      ),
    );

    expect(phase(), AgentSessionPhase.failed);
    expect(manager.attempts, ['fail']);
    expect(
      container.read(chatControllerProvider).agent.cancellationReport,
      isNull,
    );
  });
}
