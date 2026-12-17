// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'agent_event_dao.dart';

// ignore_for_file: type=lint
mixin _$AgentEventDaoMixin on DatabaseAccessor<AppDatabase> {
  $WorkspacesTable get workspaces => attachedDatabase.workspaces;
  $ConversationsTable get conversations => attachedDatabase.conversations;
  $AgentTasksTable get agentTasks => attachedDatabase.agentTasks;
  $AgentEventsTable get agentEvents => attachedDatabase.agentEvents;
  AgentEventDaoManager get managers => AgentEventDaoManager(this);
}

class AgentEventDaoManager {
  final _$AgentEventDaoMixin _db;
  AgentEventDaoManager(this._db);
  $$WorkspacesTableTableManager get workspaces =>
      $$WorkspacesTableTableManager(_db.attachedDatabase, _db.workspaces);
  $$ConversationsTableTableManager get conversations =>
      $$ConversationsTableTableManager(_db.attachedDatabase, _db.conversations);
  $$AgentTasksTableTableManager get agentTasks =>
      $$AgentTasksTableTableManager(_db.attachedDatabase, _db.agentTasks);
  $$AgentEventsTableTableManager get agentEvents =>
      $$AgentEventsTableTableManager(_db.attachedDatabase, _db.agentEvents);
}
