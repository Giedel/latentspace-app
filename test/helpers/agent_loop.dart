import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latentspace/core/ai/agent/agent_conversation.dart';
import 'package:latentspace/core/ai/agent/agent_limits.dart';
import 'package:latentspace/core/ai/agent/agent_runner.dart';
import 'package:latentspace/core/ai/agent/agent_runner_models.dart';
import 'package:latentspace/core/ai/agent/gateway/action_directory.dart';
import 'package:latentspace/core/ai/agent/gateway/action_gateway.dart';
import 'package:latentspace/core/ai/agent/tools/tool_outcome.dart';
import 'package:latentspace/core/ai/agent/tools/tool_registry.dart';
import 'package:latentspace/core/ai/runtime/inference_coordinator.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_turn.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/database/repositories/agent_event_repository.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';
import 'package:latentspace/core/services/service_providers.dart';

import '../core/notifications/fake_notification_gateway.dart';
import 'test_database.dart';

/// A call of the model.
InferenceToolCall call(
  String name, [
  Map<String, Object?> arguments = const {},
]) => InferenceToolCall(name: name, arguments: arguments);

/// A call that opens [domain] for [action].
InferenceToolCall open(String domain, String action) =>
    call(ActionDirectory.inspectDomain, {'domain': domain, 'action': action});

/// A model that replays one reply per turn.
class ScriptedModel implements StructuredInferenceEngine {
  final script = <List<InferenceTurnEvent>>[];
  final requests = <InferenceTurnRequest>[];

  void calls(List<InferenceToolCall> calls) =>
      script.add([InferenceToolCallsRequested(calls)]);

  void says(String text) => script.add([InferenceTextDelta(text)]);

  @override
  Stream<InferenceTurnEvent> generateTurn(InferenceTurnRequest request) {
    requests.add(request);
    return Stream.fromIterable(script.removeAt(0));
  }

  @override
  Future<void> cancel() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

/// The real runner, gateway, tools and an in-memory database, with a
/// [ScriptedModel].
class AgentLoop {
  AgentLoop._(this.db, this.notifications, this.container, this._inference);

  static Future<AgentLoop> create() async {
    final db = createTestDatabase();
    final notifications = FakeNotificationGateway();
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        notificationGatewayProvider.overrideWithValue(notifications),
      ],
    );
    final model = ScriptedModel();
    final inference = InferenceCoordinator(model);
    await inference.loadModel('model');
    return AgentLoop._(db, notifications, container, inference).._model = model;
  }

  final AppDatabase db;
  final FakeNotificationGateway notifications;
  final ProviderContainer container;
  final InferenceCoordinator _inference;
  late final ScriptedModel _model;
  ScriptedModel get model => _model;

  /// The tools of the app. A test can replace one of them.
  late ToolRegistry tools = container.read(toolRegistryProvider);

  late AgentConversation conversation;
  late AgentRunner runner;

  Future<void> close() async {
    container.dispose();
    await db.close();
  }

  /// Sends one message. The model replays its script, from its first turn on.
  Future<AgentRunResult> run({
    AgentLimits limits = const AgentLimits(),
    Future<ToolPermissionGrant> Function(ToolPermissionRequest request)?
    onPermission,
  }) {
    runner = AgentRunner(
      inferenceCoordinator: _inference,
      toolRegistry: tools,
      taskRepository: AgentTaskRepository(db.agentTaskDao),
      eventRepository: AgentEventRepository(db.agentEventDao),
      toolCallDao: db.agentToolCallDao,
      settingsRepository: SettingsRepository(db.settingsDao),
      limits: limits,
    );
    conversation = AgentConversation(
      gateway: ActionGateway(ActionDirectory(tools)),
      budget: _inference.inputBudget,
      instruction: 'Chat',
      history: const [],
      request: const InferenceUserMessage('request'),
    );
    return runner.runTask(
      userRequest: 'request',
      conversation: conversation,
      onPermissionDecision:
          onPermission ?? (_) async => ToolPermissionGrant.allowOnce,
    );
  }

  Future<List<AgentToolCall>> callsOf(AgentRunResult result) =>
      db.agentToolCallDao.getForTask(result.taskId);

  /// The stored outcome of each call of the task, in order.
  Future<List<ExecutionOutcome?>> outcomesOf(AgentRunResult result) async => [
    for (final call in await callsOf(result))
      outcomeOf(call.resultJson)?.outcome,
  ];

  /// What the model was told about its calls, over the whole request.
  List<Map<String, Object?>> get answers => [
    if (model.requests.isNotEmpty)
      for (final message in model.requests.last.messages)
        if (message is InferenceToolResultsMessage)
          for (final result in message.results)
            if (result.name != ActionDirectory.inspectDomain) result.response,
  ];

  Future<int> rows(String table) async =>
      (await db.customSelect('SELECT COUNT(*) AS n FROM $table').getSingle())
          .read<int>('n');

  Map<String, Object?> resultOf(AgentToolCall call) =>
      jsonDecode(call.resultJson!) as Map<String, Object?>;
}
