import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ai/agent/agent_coordinator.dart';
import '../ai/agent/agent_runner.dart';
import '../ai/agent/tools/filesystem_tools.dart';
import '../ai/agent/tools/tool_registry.dart';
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

/// Registry of tools exposed to the agent runner.
final toolRegistryProvider = Provider<ToolRegistry>(
  (ref) => createFilesystemToolRegistry(),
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
