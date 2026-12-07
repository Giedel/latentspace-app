import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ai/agent/agent_runner.dart';
import '../ai/agent/tools/filesystem_tools.dart';
import '../ai/agent/tools/tool_registry.dart';
import '../ai/runtime/engines/litert/litert_engine.dart';
import '../ai/runtime/interfaces/inference_engine.dart';
import '../database/database_providers.dart';
import 'recovery_service.dart';

/// Startup/recovery service for interrupted tasks.
final recoveryServiceProvider = Provider<RecoveryService>(
  (ref) => RecoveryService(ref.watch(appDatabaseProvider)),
);

/// Active local inference engine. Tests override this provider with a mock.
final inferenceEngineProvider = Provider<InferenceEngine>((ref) {
  final engine = LiteRtEngine();
  ref.onDispose(engine.dispose);
  return engine;
});

/// Registry of tools exposed to the agent runner.
final toolRegistryProvider = Provider<ToolRegistry>(
  (ref) => createFilesystemToolRegistry(),
);

/// Central agent loop runner.
final agentRunnerProvider = Provider<AgentRunner>(
  (ref) => AgentRunner(
    inferenceEngine: ref.watch(inferenceEngineProvider),
    toolRegistry: ref.watch(toolRegistryProvider),
    taskRepository: ref.watch(agentTaskRepositoryProvider),
    eventRepository: ref.watch(agentEventRepositoryProvider),
    toolCallDao: ref.watch(agentToolCallDaoProvider),
    settingsRepository: ref.watch(settingsRepositoryProvider),
  ),
);
