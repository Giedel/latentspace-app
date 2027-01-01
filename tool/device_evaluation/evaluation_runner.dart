import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latentspace/core/ai/agent/agent_runner_models.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/runtime/inference_coordinator.dart';
import 'package:latentspace/core/ai/runtime/model_lifecycle/model_lifecycle_state.dart';
import 'package:latentspace/core/conversations/conversation_status.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/navigation/app_navigation_gateway.dart';
import 'package:latentspace/core/services/agent_workspace_providers.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/chat/controllers/chat_controller.dart';
import 'package:latentspace/features/chat/models/chat_state.dart';
import 'package:latentspace/features/chat/services/direct_chat_session.dart';
import 'package:path/path.dart' as p;

import '../../test/core/notifications/fake_notification_gateway.dart';
import '../../test/core/research/research_test_fakes.dart';
import 'evaluation_case.dart';
import 'evaluation_world.dart';
import 'recording_engine.dart';

/// Runs one request through the real chat, model, and tools.
///
/// The data lives in memory and in [temporary]. Notifications and the web are
/// replaced, so the user's data, reminders, and network are never touched.
class EvaluationRunner {
  EvaluationRunner({
    required this.inference,
    required this.temporary,
    this.recording,
    this.limit = const Duration(minutes: 3),
  });

  final InferenceCoordinator inference;
  final Directory temporary;
  final RecordingEngine? recording;

  /// A request that takes longer is stopped and counts as an error.
  final Duration limit;

  Future<EvaluationResult> run(EvaluationCase test) async {
    final database = AppDatabase(NativeDatabase.memory());
    final base = await temporary.createTemp('evaluation_');
    final container = _container(database, base);
    try {
      return await _run(test, container, database, base);
    } finally {
      // Otherwise the next request waits until this chat is prepared again.
      await container.read(directChatSessionProvider).cancelPreparation();
      container.dispose();
      await database.close();
      await base.delete(recursive: true);
    }
  }

  ProviderContainer _container(AppDatabase database, Directory base) {
    final navigation = AppNavigationGateway()
      ..configure(
        onPrimarySelected: (_) {},
        routeBuilder: (_, _) => throw StateError('No pages in the evaluation'),
      );
    return ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        inferenceCoordinatorProvider.overrideWithValue(inference),
        modelLifecycleStateProvider.overrideWith(
          (ref) => Stream.value(
            const ModelLifecycleState(phase: ModelLifecyclePhase.ready),
          ),
        ),
        notificationGatewayProvider.overrideWithValue(
          FakeNotificationGateway(),
        ),
        appNavigationGatewayProvider.overrideWithValue(navigation),
        webSearchProvider.overrideWithValue(const EvaluationSearch()),
        researchHttpClientProvider.overrideWithValue(const EvaluationWeb()),
        researchHostResolverProvider.overrideWithValue(
          FakeHostResolver({
            'example.com': const [publicAddress],
          }),
        ),
        agentWorkspaceBaseDirectoryProvider.overrideWith(
          (ref) => Directory(p.join(base.path, 'agent_workspace')),
        ),
      ],
    );
  }

  Future<EvaluationResult> _run(
    EvaluationCase test,
    ProviderContainer container,
    AppDatabase database,
    Directory base,
  ) async {
    await seedWorld(container, DateTime.now());
    if (test.useFiles) {
      await container.read(agentWorkspaceProvider.future);
      File(p.join(base.path, 'agent_workspace', 'workspace', 'budget.txt'))
          .writeAsStringSync('Food budget for the month: 5000 pesos');
    }
    final before = await readWorld(database, base);

    final prompts = <String>[];
    final clock = Stopwatch();
    Duration? firstWords;
    var previousMessage = '';
    final subscription = container.listen(chatControllerProvider, (_, state) {
      if (clock.isRunning && _hasWords(state, previousMessage)) {
        firstWords ??= clock.elapsed;
      }
      _answerPrompt(container, test, state, prompts);
    }, fireImmediately: true);
    final chat = container.read(chatControllerProvider.notifier);
    ChatState state() => container.read(chatControllerProvider);

    String? error;
    Duration? stopTime;
    EvaluationResult? beforeSecondTurn;
    recording?.beforeSecondTurn = () async {
      final words = state().streamingContent ?? '';
      final introduction = state().agent.introduction;
      beforeSecondTurn = EvaluationResult(
        test: test,
        changes: compareWorlds(before, await readWorld(database, base)),
        answer: words.startsWith(introduction)
            ? words.substring(introduction.length).trim()
            : words.trim(),
        introduction: introduction,
        calls: await _calls(database),
        prompts: [...prompts],
        firstWords: firstWords,
        total: clock.elapsed,
      );
    };
    try {
      for (final message in test.messages) {
        // Only an extra turn for the last message can be compared.
        beforeSecondTurn = null;
        // People need a moment to type, and the app uses it to get ready.
        await _untilPrepared();
        firstWords = null;
        previousMessage = state().messages.lastOrNull?.id ?? '';
        clock
          ..reset()
          ..start();
        await chat.sendMessage(message, enableFilesystem: test.useFiles);
        if (test.stop) {
          await _until(() => firstWords != null || !state().isBusy);
          final stopping = Stopwatch()..start();
          // The same choice as the Stop button.
          await (state().hasActiveAgent
              ? chat.cancelAgentTask()
              : chat.cancelChat());
          await _until(() => !state().isBusy);
          stopTime = stopping.elapsed;
        }
        await _until(() => !state().isBusy);
        clock.stop();
      }
      error = state().errorMessage ?? state().agent.errorMessage;
    } on TimeoutException {
      error = 'took longer than ${limit.inMinutes} minutes';
      await chat.cancelAgentTask();
      await chat.cancelChat();
      await _until(() => !state().isBusy);
    }
    final introduction = state().agent.introduction;
    final result = EvaluationResult(
      test: test,
      changes: compareWorlds(before, await readWorld(database, base)),
      answer: await _lastAnswer(container, introduction),
      introduction: introduction,
      calls: await _calls(database),
      prompts: prompts,
      firstWords: firstWords,
      total: clock.elapsed,
      stopTime: stopTime,
      error: error,
      beforeSecondTurn: beforeSecondTurn,
    );
    recording?.beforeSecondTurn = null;
    subscription.close();
    return result;
  }

  /// Whether the answer to the current message shows anything yet. The last
  /// answer stays in the state for a moment.
  static bool _hasWords(ChatState state, String previousMessage) =>
      state.isBusy &&
      state.streamingMessageId != null &&
      state.streamingMessageId != previousMessage &&
      (state.streamingContent ?? '').trim().isNotEmpty;

  void _answerPrompt(
    ProviderContainer container,
    EvaluationCase test,
    ChatState state,
    List<String> prompts,
  ) {
    final request = state.agent.permissionRequest;
    if (request == null) return;
    final prompt = '${request.toolName}: ${request.target ?? ''}';
    // Answered after the state change that is being reported.
    scheduleMicrotask(() {
      final waiting = container.read(chatControllerProvider).agent;
      if (!identical(waiting.permissionRequest, request)) return;
      prompts.add(prompt);
      container
          .read(chatControllerProvider.notifier)
          .resolvePermission(
            test.allow
                ? ToolPermissionGrant.allowOnce
                : ToolPermissionGrant.deny,
          );
    });
  }

  Future<String> _lastAnswer(
    ProviderContainer container,
    String introduction,
  ) async {
    final id = container.read(chatControllerProvider).conversationId;
    if (id == null) return '';
    final messages = await container
        .read(conversationManagerProvider)
        .getContextMessages(id);
    final text = messages
        .where((message) => message.role == ConversationRole.assistant)
        .lastOrNull
        ?.content;
    if (text == null) return '';
    return (text.startsWith(introduction)
            ? text.substring(introduction.length)
            : text)
        .trim();
  }

  Future<List<({String name, String arguments, bool succeeded})>> _calls(
    AppDatabase database,
  ) async {
    final tasks = await database.agentTaskDao.getByStatuses(
      AgentTaskStatus.all,
    );
    return [
      for (final task in tasks)
        for (final call in await database.agentToolCallDao.getForTask(task.id))
          (
            name: call.toolName,
            arguments: call.argumentsJson,
            succeeded: call.resultJson != null && call.errorDetails == null,
          ),
    ];
  }

  Future<void> _untilPrepared() async {
    final waiting = Stopwatch()..start();
    while (!inference.isGenerating && waiting.elapsedMilliseconds < 500) {
      await Future<void>.delayed(_step);
    }
    await _until(() => !inference.isGenerating);
  }

  Future<void> _until(bool Function() done) async {
    final waiting = Stopwatch()..start();
    while (!done()) {
      if (waiting.elapsed > limit) throw TimeoutException('evaluation', limit);
      await Future<void>.delayed(_step);
    }
  }

  static const _step = Duration(milliseconds: 20);
}
