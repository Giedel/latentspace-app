import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../ai/agent/agent_coordinator.dart';
import '../ai/agent/agent_runner.dart';
import '../ai/agent/tools/finance/finance_tools.dart';
import '../ai/agent/tools/memory/memory_tools.dart';
import '../ai/agent/tools/notes/notes_tools.dart';
import '../ai/agent/tools/research/research_tools.dart';
import '../ai/agent/tools/scheduling/scheduling_tools.dart';
import '../ai/agent/tools/tool_registry.dart';
import '../ai/agent/tools/tool_registry_factory.dart';
import '../ai/application_catalog.dart';
import '../ai/runtime/engines/litert/litert_engine.dart';
import '../ai/runtime/inference_coordinator.dart';
import '../ai/runtime/interfaces/inference_engine.dart';
import '../ai/runtime/model_manager/model_download_service.dart';
import '../ai/runtime/model_manager/model_file_manager.dart';
import '../cancellation/cancellation_report_reader.dart';
import '../cancellation/cancelled_interaction_cleanup.dart';
import '../database/database_providers.dart';
import '../data/domain_data_change.dart';
import '../filesystem/filesystem_reversal_handler.dart';
import '../finance/finance_service.dart';
import '../memory/memory_retriever.dart';
import '../memory/memory_service.dart';
import '../notes/notes_reversal_handler.dart';
import '../notes/notes_service.dart';
import '../notifications/flutter_local_notifications_gateway.dart';
import '../notifications/notification_gateway.dart';
import '../notifications/reminder_notification_service.dart';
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

/// Shared post-commit stream for mounted feature providers.
final domainDataChangeNotifierProvider =
    NotifierProvider<DomainDataChangeNotifier, DomainDataChange?>(
      DomainDataChangeNotifier.new,
    );

/// A revision that changes only for the requested domain category.
final domainDataChangeRevisionProvider =
    Provider.family<int, DomainDataCategory>((ref, category) {
      final change = ref.watch(domainDataChangeNotifierProvider);
      return change?.category == category ? change!.sequence : 0;
    });

/// Startup/recovery service for interrupted tasks.
final recoveryServiceProvider = Provider<RecoveryService>(
  (ref) => RecoveryService(ref.watch(appDatabaseProvider)),
);

/// Startup recovery summary retained for History and user-visible alerts.
final startupRecoveryResultProvider = Provider<RecoveryResult?>((ref) => null);

/// Central read-only catalog of real application pages.
final applicationCatalogProvider = Provider<ApplicationCatalog>(
  (ref) => ApplicationCatalog(),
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

/// Platform file access for models in the app-private runtime directory.
final modelFileManagerProvider = Provider<ModelFileManager>(
  (ref) => ModelFileManager(),
);

/// Integrity-checked model download service with app-private storage checks.
final modelDownloadServiceProvider = Provider<ModelDownloadService>((ref) {
  final service = ModelDownloadService(
    availableStorageBytes: () =>
        ref.read(modelFileManagerProvider).getAvailableStorageBytes(),
  );
  ref.onDispose(service.close);
  return service;
});

/// Notes business rules over the shared Notes DAO.
///
/// The journal DAO is injected so agent-tool mutations can record their
/// reversal metadata in the same database transaction.
final notesServiceProvider = Provider<NotesService>(
  (ref) => NotesService(
    ref.watch(notesDaoProvider),
    journal: ref.watch(domainActionJournalDaoProvider),
    onChanged: ref.read(domainDataChangeNotifierProvider.notifier).publish,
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
    onChanged: ref.read(domainDataChangeNotifierProvider.notifier).publish,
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
    onChanged: ref.read(domainDataChangeNotifierProvider.notifier).publish,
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
    onChanged: ref.read(domainDataChangeNotifierProvider.notifier).publish,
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
  return createAgentToolRegistry(
    domainTools: [
      ...createNotesTools(notesService),
      ...createFinanceTools(financeService),
      ...createSchedulingTools(schedulingService, notifications),
      ...createResearchTools(researchService),
      ...createMemoryTools(memoryService),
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
