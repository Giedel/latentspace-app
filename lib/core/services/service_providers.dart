import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ai/agent/agent_coordinator.dart';
import '../ai/agent/agent_runner.dart';
import '../ai/agent/tools/tool_registry.dart';
import '../ai/agent/tools/tool_registry_factory.dart';
import '../ai/runtime/engines/litert/litert_engine.dart';
import '../ai/runtime/inference_coordinator.dart';
import '../ai/runtime/interfaces/inference_engine.dart';
import '../database/database_providers.dart';
import 'agent_workspace_providers.dart';
import 'recovery_service.dart';

/// Startup/recovery service for interrupted tasks.
final recoveryServiceProvider = Provider<RecoveryService>(
  (ref) => RecoveryService(ref.watch(appDatabaseProvider)),
);

/// Active local inference engine. Tests override this provider with a mock.
final inferenceEngineProvider = Provider<InferenceEngine>((ref) {
  return LiteRtEngine();
});

/// Shared, serialized access to the local inference engine.
final inferenceCoordinatorProvider = Provider<InferenceCoordinator>((ref) {
  final coordinator = InferenceCoordinator(ref.watch(inferenceEngineProvider));
  ref.onDispose(() => unawaited(coordinator.dispose()));
  return coordinator;
});

/// App-scoped registry of tools exposed to the agent runner.
///
/// This provider is the composition root for agent tools. When a real domain
/// service exists, resolve it here and pass the constructed tool to the
/// factory:
///
///     final notesService = ref.watch(notesServiceProvider);
///     return createAgentToolRegistry(
///       domainTools: [CreateNoteTool(notesService)],
///     );
///
/// Services are passed through tool constructors, never through `ToolContext`
/// or a global lookup.
final toolRegistryProvider = Provider<ToolRegistry>(
  (ref) => createAgentToolRegistry(),
);

/// Central agent loop runner.
final agentRunnerProvider = Provider<AgentRunner>(
  (ref) => AgentRunner(
    inferenceCoordinator: ref.watch(inferenceCoordinatorProvider),
    toolRegistry: ref.watch(toolRegistryProvider),
    taskRepository: ref.watch(agentTaskRepositoryProvider),
    eventRepository: ref.watch(agentEventRepositoryProvider),
    toolCallDao: ref.watch(agentToolCallDaoProvider),
    settingsRepository: ref.watch(settingsRepositoryProvider),
  ),
);

/// Coordinates agent tasks initiated from Chat or the legacy task page.
final agentCoordinatorProvider = Provider<AgentCoordinator>(
  (ref) => AgentCoordinator(
    runner: ref.watch(agentRunnerProvider),
    workspaceLoader: () => ref.read(agentWorkspaceProvider.future),
  ),
);
