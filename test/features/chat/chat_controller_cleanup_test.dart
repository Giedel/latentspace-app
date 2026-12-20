import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_coordinator.dart';
import 'package:latentspace/core/ai/agent/agent_runner_models.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_engine.dart';
import 'package:latentspace/core/cancellation/cancellation_cleanup_result.dart';
import 'package:latentspace/core/conversations/conversation_manager.dart';
import 'package:latentspace/core/conversations/conversation_status.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/services/agent_workspace.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/agent/models/agent_task_session_state.dart';
import 'package:latentspace/features/chat/controllers/chat_controller.dart';

import '../../helpers/test_database.dart';

/// Engine that is never used by these controller tests.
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

/// Records every finalization attempt before delegating to the real manager.
class _RecordingConversationManager extends ConversationManager {
  _RecordingConversationManager(AppDatabase database)
    : super(database.conversationDao);

  final List<String> attempts = [];

  @override
  Future<void> completeAssistantMessage(
    String messageId, {
    required String content,
  }) {
    attempts.add('complete');
    return super.completeAssistantMessage(messageId, content: content);
  }

  @override
  Future<void> cancelAssistantMessage(
    String messageId, {
    required String content,
  }) {
    attempts.add('cancel');
    return super.cancelAssistantMessage(messageId, content: content);
  }

  @override
  Future<void> failAssistantMessage(
    String messageId, {
    required String content,
  }) {
    attempts.add('fail');
    return super.failAssistantMessage(messageId, content: content);
  }
}

/// Returns a scripted result instead of running the agent loop.
class _StubCoordinator extends AgentCoordinator {
  _StubCoordinator({
    required super.runner,
    required this.result,
    this.onRun,
  }) : super(workspaceLoader: _unusedWorkspace);

  final AgentRunResult result;

  /// Simulates what happened before the result was returned, for example a
  /// cleanup that deleted the assistant message.
  final Future<void> Function(String? assistantMessageId)? onRun;

  static Future<AgentWorkspace> _unusedWorkspace() {
    throw UnimplementedError('The stub never loads a workspace');
  }

  @override
  Future<AgentRunResult> runTask({
    required String userRequest,
    required UnderstandingConfirmationHandler onUnderstandingConfirmation,
    String? conversationId,
    String? title,
    String? userMessageId,
    String? assistantMessageId,
    bool enableFilesystem = false,
    ToolPermissionHandler? onPermissionRequest,
    ToolPermissionDecisionHandler? onPermissionDecision,
    void Function(String taskId)? onTaskCreated,
  }) async {
    await onRun?.call(assistantMessageId);
    return result;
  }
}

void main() {
  late AppDatabase database;
  late _RecordingConversationManager manager;
  late ProviderContainer container;
  late _StubCoordinator stub;

  setUp(() {
    database = createTestDatabase();
    manager = _RecordingConversationManager(database);
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        inferenceEngineProvider.overrideWithValue(
          const _NoopInferenceEngine(),
        ),
        conversationManagerProvider.overrideWithValue(manager),
        agentCoordinatorProvider.overrideWith((ref) => stub),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await database.close();
  });

  Future<void> runAgent(
    AgentRunResult result, {
    Future<void> Function(String? assistantMessageId)? onRun,
  }) async {
    stub = _StubCoordinator(
      runner: container.read(agentRunnerProvider),
      result: result,
      onRun: onRun,
    );
    await container
        .read(chatControllerProvider.notifier)
        .startAgentTask('Do the thing');
  }

  AgentSessionPhase phase() => container.read(chatControllerProvider).agent.phase;

  test('skips finalization when cleanup removed the history', () async {
    await runAgent(
      const AgentRunResult(
        taskId: 'task-1',
        status: AgentTaskStatus.cancelled,
        cancellationCleanup: CancellationCleanupResult(
          taskId: 'task-1',
          status: CancellationCleanupStatus.cleaned,
          removedMessages: 2,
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
  });

  test('keeps finalization for alreadyCleaned', () async {
    await runAgent(
      const AgentRunResult(
        taskId: 'task-1',
        status: AgentTaskStatus.cancelled,
        cancellationCleanup: CancellationCleanupResult(
          taskId: 'task-1',
          status: CancellationCleanupStatus.alreadyCleaned,
        ),
      ),
    );

    expect(phase(), AgentSessionPhase.cancelled);
    expect(manager.attempts, ['cancel']);
    final conversationId = container.read(chatControllerProvider).conversationId!;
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
      await runAgent(
        AgentRunResult(
          taskId: 'task-1',
          status: AgentTaskStatus.cancelled,
          cancellationCleanup: CancellationCleanupResult(
            taskId: 'task-1',
            status: status,
          ),
        ),
      );

      expect(phase(), AgentSessionPhase.cancelled);
      expect(manager.attempts, ['cancel']);
    });
  }

  test('keeps finalization when no cleanup result exists', () async {
    await runAgent(
      const AgentRunResult(
        taskId: 'task-1',
        status: AgentTaskStatus.cancelled,
      ),
    );

    expect(phase(), AgentSessionPhase.cancelled);
    expect(manager.attempts, ['cancel']);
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
  });
}
