import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../ai/agent/agent_coordinator.dart';
import '../ai/agent/agent_runner.dart';
import '../ai/agent/tools/finance/finance_tools.dart';
import '../ai/agent/tools/memory/memory_tools.dart';
import '../ai/agent/tools/navigation/open_app_destination_tool.dart';
import '../ai/agent/tools/notes/notes_tools.dart';
import '../ai/agent/tools/research/research_tools.dart';
import '../ai/agent/tools/scheduling/scheduling_tools.dart';
import '../ai/agent/tools/tool_registry.dart';
import '../ai/agent/tools/tool_registry_factory.dart';
import '../ai/runtime/engines/litert/litert_engine.dart';
import '../ai/application_knowledge/application_knowledge_retriever.dart';
import '../ai/runtime/budget/inference_budget_policy.dart';
import '../ai/runtime/budget/inference_input_budget.dart';
import '../ai/runtime/inference_coordinator.dart';
import '../ai/runtime/interfaces/inference_engine.dart';
import '../ai/runtime/model_lifecycle/model_download_service.dart';
import '../ai/runtime/model_lifecycle/model_lifecycle_manager.dart';
import '../ai/runtime/model_lifecycle/model_lifecycle_state.dart';
import '../cancellation/cancellation_report_reader.dart';
import '../cancellation/cancelled_interaction_cleanup.dart';
import '../database/database_providers.dart';
import '../export/export_service.dart';
import '../export/file_chooser.dart';
import '../export/file_saver.dart';
import '../filesystem/filesystem_reversal_handler.dart';
import '../finance/finance_service.dart';
import '../memory/memory_retriever.dart';
import '../memory/memory_service.dart';
import '../navigation/app_navigation_gateway.dart';
import '../notes/notes_reversal_handler.dart';
import '../notes/notes_service.dart';
import '../notifications/flutter_local_notifications_gateway.dart';
import '../notifications/notification_gateway.dart';
import '../notifications/device_time_zone.dart';
import '../notifications/reminder_notification_service.dart';
import '../preferences/app_preferences.dart';
import '../research/host_resolver.dart';
import '../research/research_http_client.dart';
import '../research/research_service.dart';
import '../research/research_source.dart';
import '../research/web_page_fetcher.dart';
import '../research/web_search.dart';
import '../reversal/journal_reversal_service.dart';
import '../reversal/reversal_handler_registry.dart';
import '../reversal/reversal_service.dart';
import '../scheduling/scheduling_service.dart';
import '../scheduling/scheduling_time.dart';
import 'agent_workspace_providers.dart';
import 'recovery_service.dart';
import '../speech/speech_service.dart';
import '../speech/voice_pack.dart';
import '../speech/voice_pack_service.dart';
import '../startup/startup_timing.dart';
import '../trash/trash_service.dart';
import '../../features/settings/controllers/text_scale_controller.dart';
import '../../features/settings/controllers/theme_controller.dart';

/// Startup/recovery service for interrupted tasks.
final recoveryServiceProvider = Provider<RecoveryService>(
  (ref) => RecoveryService(ref.watch(appDatabaseProvider)),
);

/// Shared monotonic startup clock. Production overrides this from `main` so
/// pre-runApp and post-frame milestones use one process timeline.
final startupTimingProvider = Provider<StartupTiming>((ref) => StartupTiming());

/// Runs task recovery once before the interactive shell is allowed to open.
/// An incomplete recovery keeps task views gated and offers a safe retry.
final startupRecoveryProvider = FutureProvider<void>((ref) async {
  final timing = ref.watch(startupTimingProvider);
  timing.mark('task.recovery.begin');
  try {
    final result = await ref
        .watch(recoveryServiceProvider)
        .recoverInterruptedTasks(
          onDatabaseReady: () => timing.mark('database.ready'),
        );
    if (result.failedCount > 0) {
      timing.mark('task.recovery.complete', outcome: 'partial_failure');
      throw StartupRecoveryException(result.failedCount);
    }
    timing.mark('task.recovery.complete');
  } catch (_) {
    timing.mark('task.recovery.complete', outcome: 'failed');
    rethrow;
  }
});

/// Applies the device zone after the first frame and before scheduling UI is
/// revealed. The service itself falls back safely when detection fails.
final startupTimeZoneProvider = FutureProvider<void>((ref) async {
  final timing = ref.watch(startupTimingProvider);
  try {
    final applied = await ref
        .watch(deviceTimeZoneProvider)
        .apply()
        .timeout(const Duration(seconds: 2));
    timing.mark(
      'timezone.ready',
      outcome: applied == null ? 'fallback' : 'applied',
    );
  } catch (_) {
    timing.mark('timezone.ready', outcome: 'unavailable');
  }
});

/// Loads saved presentation settings after the startup page is visible.
final startupPreferencesProvider = FutureProvider<void>((ref) async {
  final preferences = await AppPreferences.load(
    ref.watch(settingsRepositoryProvider),
  );
  ref
      .read(themeModeControllerProvider.notifier)
      .applyStartupPreference(preferences.themeMode);
  ref
      .read(textScaleControllerProvider.notifier)
      .applyStartupPreference(preferences.textScale);
  ref.watch(startupTimingProvider).mark('settings.available');
});

/// A feature may enter the shell only after data recovery and presentation
/// prerequisites are settled. These futures are cached by Riverpod.
final startupPrerequisitesProvider = FutureProvider<void>((ref) async {
  await ref.watch(startupRecoveryProvider.future);
  await ref.watch(startupTimeZoneProvider.future);
  await ref.watch(startupPreferencesProvider.future);
});

/// Notification reconciliation is independent of shell readiness and begins
/// after time-zone initialization. Riverpod caches this future for the app.
final notificationStartupProvider = FutureProvider<void>((ref) async {
  await ref.watch(startupTimeZoneProvider.future);
  final service = ref.watch(reminderNotificationServiceProvider);
  try {
    await service.initialize();
    await service.sweepDelivered();
    await service.reconcile();
  } catch (error) {
    debugPrint('Notification startup failed: $error');
  }
});

/// Erases memories whose 30 days after deletion or expiry are over.
///
/// Runs once per start, after the app is ready to use. The pass is a single
/// transaction, so a failure changes nothing; the next start tries again.
final memoryMaintenanceProvider = FutureProvider<void>((ref) async {
  try {
    await ref.watch(startupPrerequisitesProvider.future);
    final start = await ref.read(trashServiceProvider).retentionStart();
    await ref.read(memoryServiceProvider).runMaintenance(retentionStart: start);
  } catch (error) {
    debugPrint('Memory maintenance failed: $error');
  }
});

/// Writes the user's data as JSON.
final exportServiceProvider = Provider<ExportService>(
  (ref) => ExportService(
    database: ref.watch(appDatabaseProvider),
    notes: ref.watch(notesServiceProvider),
    scheduling: ref.watch(schedulingServiceProvider),
    finance: ref.watch(financeServiceProvider),
    memory: ref.watch(memoryServiceProvider),
  ),
);

/// Saves files where the user chooses, outside the app.
final fileSaverProvider = Provider<FileSaver>((ref) => const PickerFileSaver());

/// Lets the user pick a file from outside the app.
final fileChooserProvider = Provider<FileChooser>(
  (ref) => const PickerFileChooser(),
);

/// Speech input and output of the device.
final speechServiceProvider = Provider<SpeechService>(
  (ref) => PlatformSpeechService(
    chosenVoice: () async => voiceForKey(
      await ref.read(settingsRepositoryProvider).getString(assistantVoiceKey),
    ),
    usesSlowVoice: () async =>
        await ref.read(settingsRepositoryProvider).getBool(usesSlowVoiceKey) ??
        false,
  ),
);

/// The setting with the voice of the assistant, see [voiceForKey].
const assistantVoiceKey = 'assistant_voice';

/// Whether a chosen voice speaks even where [SpeechService.keepsUp] is false.
const usesSlowVoiceKey = 'assistant_voice_even_if_slow';

/// Downloads and removes the natural voices.
final voicePackServiceProvider = Provider<VoicePackService>(
  (ref) => PlatformVoicePackService(),
);

/// Deleted items of every domain, with restore and permanent deletion.
final trashServiceProvider = Provider<TrashService>(
  (ref) => TrashService(
    database: ref.watch(appDatabaseProvider),
    settings: ref.watch(settingsRepositoryProvider),
    notes: ref.watch(notesServiceProvider),
    scheduling: ref.watch(schedulingServiceProvider),
    finance: ref.watch(financeServiceProvider),
    memory: ref.watch(memoryServiceProvider),
    notifications: ref.watch(reminderNotificationServiceProvider),
  ),
);

/// Erases items that have been in the trash for the whole retention period.
///
/// Runs once per start, after the app is ready to use.
final trashMaintenanceProvider = FutureProvider<void>((ref) async {
  try {
    await ref.watch(startupPrerequisitesProvider.future);
    await ref.read(trashServiceProvider).eraseExpired();
  } catch (error) {
    debugPrint('Trash maintenance failed: $error');
  }
});

class StartupRecoveryException implements Exception {
  const StartupRecoveryException(this.failedCount);

  final int failedCount;
}

final deviceTimeZoneProvider = Provider<DeviceTimeZone>(
  (ref) => DeviceTimeZone(),
);

/// Active local inference engine. Tests override this provider with a mock.
final inferenceEngineProvider = Provider<InferenceEngine>((ref) {
  return LiteRtEngine();
});

/// Shared, serialized access to the local inference engine.
final inferenceCoordinatorProvider = Provider<InferenceCoordinator>((ref) {
  final coordinator = InferenceCoordinator(
    ref.watch(inferenceEngineProvider),
    inputBudget: ref.watch(inferenceInputBudgetProvider),
  );
  ref.onDispose(() => unawaited(coordinator.dispose()));
  return coordinator;
});

/// Android's durable model download service.
final modelDownloadServiceProvider = Provider<ModelDownloadService>(
  (ref) => PlatformModelDownloadService(),
);

/// Single application-wide owner of the fixed model's installation lifecycle.
final modelLifecycleManagerProvider = Provider<ModelLifecycleManager>((ref) {
  ref.read(startupTimingProvider).mark('model.lifecycle.begin');
  final manager = ModelLifecycleManager(
    downloadService: ref.watch(modelDownloadServiceProvider),
    inferenceCoordinator: ref.watch(inferenceCoordinatorProvider),
    startupTiming: ref.read(startupTimingProvider),
  );
  unawaited(manager.initialize());
  ref.onDispose(() => unawaited(manager.dispose()));
  return manager;
});

/// Observable readiness and download state for startup and app UI.
final modelLifecycleStateProvider = StreamProvider<ModelLifecycleState>(
  (ref) => ref.watch(modelLifecycleManagerProvider).states.map((state) {
    if (state.phase == ModelLifecyclePhase.ready) {
      ref.read(startupTimingProvider).mark('model.ready');
    }
    return state;
  }),
);

/// Configurable, model-independent input-budget policy shared by chat and
/// agent prompts. Defaults come from the observed runtime input limit.
final inferenceBudgetPolicyProvider = Provider<InferenceBudgetPolicy>(
  (ref) => InferenceBudgetPolicy(),
);

/// Central prompt-budget planner used by chat, agent, and coordinator paths.
final inferenceInputBudgetProvider = Provider<InferenceInputBudget>(
  (ref) =>
      InferenceInputBudget(policy: ref.watch(inferenceBudgetPolicyProvider)),
);

/// Bounded, relevance-scoped application knowledge for assistant prompts.
final applicationKnowledgeRetrieverProvider =
    Provider<ApplicationKnowledgeRetriever>(
      (ref) => const ApplicationKnowledgeRetriever(),
    );

/// Notes business rules over the shared Notes DAO.
///
/// The journal DAO is injected so agent-tool mutations can record their
/// reversal metadata in the same database transaction.
final notesServiceProvider = Provider<NotesService>(
  (ref) => NotesService(
    ref.watch(notesDaoProvider),
    journal: ref.watch(domainActionJournalDaoProvider),
  ),
);

/// Finance business rules over the three finance DAOs.
///
/// The service owns validation, integer minor-unit money and UTC-midnight
/// dates; agent tools and UI only call it and never touch the DAOs or the
/// database directly.
final financeServiceProvider = Provider<FinanceService>((ref) {
  final database = ref.watch(appDatabaseProvider);
  return FinanceService(
    categories: database.financeCategoryDao,
    transactions: database.financeTransactionDao,
    budgets: database.financeBudgetDao,
  );
});

/// Memory business rules over the four memory DAOs.
///
/// The service is the only write path to the memory tables: adapters, agent
/// tools and UI call it and never touch the DAOs or the database directly.
final memoryServiceProvider = Provider<MemoryService>((ref) {
  final database = ref.watch(appDatabaseProvider);
  return MemoryService(
    items: database.memoryItemDao,
    tags: database.memoryTagDao,
    links: database.memoryLinkDao,
    events: database.memoryEventDao,
    settings: ref.watch(settingsRepositoryProvider),
  );
});

/// Bounded, sensitivity-gated memory retrieval for Chat and Agent prompts.
final memoryRetrieverProvider = Provider<MemoryRetriever>(
  (ref) => MemoryRetriever(ref.watch(memoryServiceProvider)),
);

/// Wall-clock helpers bound to the machine time zone.
///
/// The helpers resolve `tz.local` on every use, so a zone applied after this
/// provider was built (for example on app resume) is honored. The IANA
/// database is loaded on first use because app startup does not initialize it
/// yet. An already initialized database is left untouched, so a zone set by
/// the app (or a test) is never reset.
SchedulingTime _machineSchedulingTime() {
  if (!tz.timeZoneDatabase.isInitialized) {
    tzdata.initializeTimeZones();
  }
  return SchedulingTime();
}

/// Scheduling business rules over the three scheduling DAOs.
///
/// The service owns validation, UTC storage and recurrence bounds; the agent
/// tools only call it and never touch the DAOs or the database directly.
final schedulingServiceProvider = Provider<SchedulingService>((ref) {
  final database = ref.watch(appDatabaseProvider);
  return SchedulingService(
    events: database.scheduleEventDao,
    reminders: database.reminderDao,
    todos: database.todoItemDao,
    time: _machineSchedulingTime(),
  );
});

/// Platform gateway for local reminder notifications.
///
/// `main` overrides this with the instance it also initializes at startup, so
/// the app has exactly one gateway.
final notificationGatewayProvider = Provider<NotificationGateway>(
  (ref) => FlutterLocalNotificationsGateway(),
);

/// Keeps platform reminder notifications in sync with the scheduling tables.
///
/// Built from the gateway and the scheduling DAOs; the scheduling agent tools
/// call it after every mutation that changes a reminder. `main` overrides it
/// with the startup instance so one serial queue governs every platform call.
final reminderNotificationServiceProvider =
    Provider<ReminderNotificationService>((ref) {
      final database = ref.watch(appDatabaseProvider);
      return ReminderNotificationService(
        gateway: ref.watch(notificationGatewayProvider),
        reminders: database.reminderDao,
        events: database.scheduleEventDao,
        todos: database.todoItemDao,
      );
    });

/// HTTP transport for internet research.
final researchHttpClientProvider = Provider<ResearchHttpClient>((ref) {
  final client = PackageHttpResearchClient();
  ref.onDispose(client.close);
  return client;
});

/// Host name resolution for internet research.
final researchHostResolverProvider = Provider<HostResolver>(
  (ref) => const IoHostResolver(),
);

/// SSRF-safe page fetching shared by search and reading.
final webPageFetcherProvider = Provider<WebPageFetcher>(
  (ref) => WebPageFetcher(
    client: ref.watch(researchHttpClientProvider),
    hostResolver: ref.watch(researchHostResolverProvider),
  ),
);

/// Key-free web search for internet research.
final webSearchProvider = Provider<WebSearchProvider>(
  (ref) =>
      DuckDuckGoHtmlSearchProvider(fetcher: ref.watch(webPageFetcherProvider)),
);

/// Turns fetched pages into source records.
final researchSourceReaderProvider = Provider<ResearchSourceReader>(
  (ref) => ResearchSourceReader(fetcher: ref.watch(webPageFetcherProvider)),
);

/// One research entry point shared by the research agent tools.
final researchServiceProvider = Provider<ResearchService>(
  (ref) => ResearchService(
    ref.watch(webSearchProvider),
    ref.watch(researchSourceReaderProvider),
  ),
);

/// App-scoped registry of tools exposed to the agent runner.
///
/// This provider is the composition root for agent tools. Services are passed
/// through tool constructors, never through `ToolContext` or a global lookup.
final toolRegistryProvider = Provider<ToolRegistry>((ref) {
  final notesService = ref.watch(notesServiceProvider);
  final financeService = ref.watch(financeServiceProvider);
  final schedulingService = ref.watch(schedulingServiceProvider);
  final notifications = ref.watch(reminderNotificationServiceProvider);
  final researchService = ref.watch(researchServiceProvider);
  final memoryService = ref.watch(memoryServiceProvider);
  final navigationGateway = ref.watch(appNavigationGatewayProvider);
  final taskRepository = ref.watch(agentTaskRepositoryProvider);
  return createAgentToolRegistry(
    domainTools: [
      ...createNotesTools(notesService),
      ...createFinanceTools(financeService),
      ...createSchedulingTools(schedulingService, notifications),
      ...createResearchTools(researchService),
      ...createMemoryTools(memoryService),
      OpenAppDestinationTool(navigationGateway, taskRepository),
    ],
  );
});

/// Central agent loop runner.
final agentRunnerProvider = Provider<AgentRunner>(
  (ref) => AgentRunner(
    inferenceCoordinator: ref.watch(inferenceCoordinatorProvider),
    toolRegistry: ref.watch(toolRegistryProvider),
    taskRepository: ref.watch(agentTaskRepositoryProvider),
    eventRepository: ref.watch(agentEventRepositoryProvider),
    toolCallDao: ref.watch(agentToolCallDaoProvider),
    settingsRepository: ref.watch(settingsRepositoryProvider),
    memoryRetriever: ref.watch(memoryRetrieverProvider),
    inferenceBudget: ref.watch(inferenceInputBudgetProvider),
    navigationGateway: ref.watch(appNavigationGatewayProvider),
  ),
);

/// Workspace-backed reversal of one task's journaled actions.
///
/// The filesystem reversal handler must use the same sandbox and snapshot
/// store the task ran with, so the graph is composed against the provisioned
/// workspace. Cancelled-task cleanup and explicit recovery share this service
/// so both paths use the same handlers and safety rules.
final taskReversalServiceProvider = FutureProvider<JournalReversalService>((
  ref,
) async {
  final workspace = await ref.watch(agentWorkspaceProvider.future);
  return JournalReversalService(
    journal: ref.watch(domainActionJournalDaoProvider),
    reports: ref.watch(reversalFailureReportDaoProvider),
    handlers: ReversalHandlerRegistry([
      NotesReversalHandler(ref.watch(notesServiceProvider)),
      FilesystemReversalHandler(
        fileSystem: workspace.fileSystem,
        snapshots: workspace.snapshots,
        workspaceId: workspace.workspaceId,
      ),
    ]),
  );
});

/// Explicit, user-initiated recovery of a task's preserved journal entries.
final taskRecoveryServiceProvider = FutureProvider<TaskRecoveryService>((
  ref,
) async {
  return ref.watch(taskReversalServiceProvider.future);
});

/// Workspace-backed cleanup for one cancelled agent run.
///
/// The storage travels with the service because discarding a snapshot file
/// must target the store that owns it.
final cancellationCleanupProvider = FutureProvider<CancellationCleanupHandle>((
  ref,
) async {
  final workspace = await ref.watch(agentWorkspaceProvider.future);
  return (
    cleanup: CancelledInteractionCleanup(
      tasks: ref.watch(agentTaskDaoProvider),
      messages: ref.watch(conversationDaoProvider),
      journal: ref.watch(domainActionJournalDaoProvider),
      snapshots: ref.watch(fileSnapshotDaoProvider),
      reversal: await ref.watch(taskReversalServiceProvider.future),
      toolCalls: ref.watch(agentToolCallDaoProvider),
    ),
    snapshotStorage: workspace.snapshots.storage,
  );
});

/// Reads durable reversal reports for one task as safe, UI-ready reasons.
///
/// Chat never reads the report DAO or raw rows directly; a read failure
/// returns no reasons so the report falls back to verified counts.
final cancellationReportReaderProvider = Provider<CancellationReportReader>(
  (ref) => DurableCancellationReportReader(
    ref.watch(reversalFailureReportDaoProvider),
  ),
);

/// Coordinates agent tasks initiated from Chat or the legacy task page.
final agentCoordinatorProvider = Provider<AgentCoordinator>(
  (ref) => AgentCoordinator(
    runner: ref.watch(agentRunnerProvider),
    workspaceLoader: () => ref.read(agentWorkspaceProvider.future),
    cleanupLoader: () => ref.read(cancellationCleanupProvider.future),
  ),
);
