import 'package:drift/drift.dart' show TableInfo, TableUpdateQuery;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../backup/database_restore.dart';
import '../conversations/conversation_manager.dart';
import 'app_database.dart';
import 'daos/agent_event_dao.dart';
import 'daos/agent_task_dao.dart';
import 'daos/agent_tool_call_dao.dart';
import 'daos/conversation_dao.dart';
import 'daos/domain_action_journal_dao.dart';
import 'daos/file_snapshot_dao.dart';
import 'daos/memory_event_dao.dart';
import 'daos/memory_item_dao.dart';
import 'daos/memory_link_dao.dart';
import 'daos/memory_tag_dao.dart';
import 'daos/model_dao.dart';
import 'daos/notes_dao.dart';
import 'daos/reversal_failure_report_dao.dart';
import 'daos/settings_dao.dart';
import 'daos/workspace_dao.dart';
import 'repositories/agent_event_repository.dart';
import 'repositories/agent_task_repository.dart';
import 'repositories/model_repository.dart';
import 'repositories/settings_repository.dart';
import 'repositories/workspace_repository.dart';

/// Opens the on-device database, after a pending restore was applied.
AppDatabase openAppDatabase() =>
    AppDatabase.open(beforeOpen: DatabaseRestore.applyPending);

/// Owns the single [AppDatabase] instance and closes it with the provider.
///
/// Tests override this provider with an in-memory database.
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final database = openAppDatabase();
  ref.onDispose(database.close);
  return database;
});

/// Reloads a provider when its stored data changes, whoever changed it.
///
/// Screens stay open in the background, so without this they would miss what
/// the assistant adds, edits, or deletes.
extension ReloadOnDataChange on Ref {
  void reloadWhenChanged(
    List<TableInfo> Function(AppDatabase database) tables,
  ) {
    final database = watch(appDatabaseProvider);
    final changes = database
        .tableUpdates(TableUpdateQuery.onAllTables(tables(database)))
        .listen((_) => invalidateSelf());
    onDispose(changes.cancel);
  }
}

final workspaceDaoProvider = Provider<WorkspaceDao>(
  (ref) => ref.watch(appDatabaseProvider).workspaceDao,
);

final agentTaskDaoProvider = Provider<AgentTaskDao>(
  (ref) => ref.watch(appDatabaseProvider).agentTaskDao,
);

final agentEventDaoProvider = Provider<AgentEventDao>(
  (ref) => ref.watch(appDatabaseProvider).agentEventDao,
);

final agentToolCallDaoProvider = Provider<AgentToolCallDao>(
  (ref) => ref.watch(appDatabaseProvider).agentToolCallDao,
);

final fileSnapshotDaoProvider = Provider<FileSnapshotDao>(
  (ref) => ref.watch(appDatabaseProvider).fileSnapshotDao,
);

final conversationDaoProvider = Provider<ConversationDao>(
  (ref) => ref.watch(appDatabaseProvider).conversationDao,
);

final modelDaoProvider = Provider<ModelDao>(
  (ref) => ref.watch(appDatabaseProvider).modelDao,
);

final settingsDaoProvider = Provider<SettingsDao>(
  (ref) => ref.watch(appDatabaseProvider).settingsDao,
);

final notesDaoProvider = Provider<NotesDao>(
  (ref) => ref.watch(appDatabaseProvider).notesDao,
);

final domainActionJournalDaoProvider = Provider<DomainActionJournalDao>(
  (ref) => ref.watch(appDatabaseProvider).domainActionJournalDao,
);

final reversalFailureReportDaoProvider = Provider<ReversalFailureReportDao>(
  (ref) => ref.watch(appDatabaseProvider).reversalFailureReportDao,
);

final memoryItemDaoProvider = Provider<MemoryItemDao>(
  (ref) => ref.watch(appDatabaseProvider).memoryItemDao,
);

final memoryTagDaoProvider = Provider<MemoryTagDao>(
  (ref) => ref.watch(appDatabaseProvider).memoryTagDao,
);

final memoryLinkDaoProvider = Provider<MemoryLinkDao>(
  (ref) => ref.watch(appDatabaseProvider).memoryLinkDao,
);

final memoryEventDaoProvider = Provider<MemoryEventDao>(
  (ref) => ref.watch(appDatabaseProvider).memoryEventDao,
);

final workspaceRepositoryProvider = Provider<WorkspaceRepository>(
  (ref) => WorkspaceRepository(ref.watch(workspaceDaoProvider)),
);

final conversationManagerProvider = Provider<ConversationManager>(
  (ref) => ConversationManager(ref.watch(conversationDaoProvider)),
);

final agentTaskRepositoryProvider = Provider<AgentTaskRepository>(
  (ref) => AgentTaskRepository(ref.watch(agentTaskDaoProvider)),
);

final agentEventRepositoryProvider = Provider<AgentEventRepository>(
  (ref) => AgentEventRepository(ref.watch(agentEventDaoProvider)),
);

final modelRepositoryProvider = Provider<ModelRepository>(
  (ref) => ModelRepository(ref.watch(modelDaoProvider)),
);

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => SettingsRepository(ref.watch(settingsDaoProvider)),
);
