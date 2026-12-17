// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'agent_tool_call_dao.dart';

// ignore_for_file: type=lint
mixin _$AgentToolCallDaoMixin on DatabaseAccessor<AppDatabase> {
  $WorkspacesTable get workspaces => attachedDatabase.workspaces;
  $ConversationsTable get conversations => attachedDatabase.conversations;
  $AgentTasksTable get agentTasks => attachedDatabase.agentTasks;
  $AgentToolCallsTable get agentToolCalls => attachedDatabase.agentToolCalls;
  AgentToolCallDaoManager get managers => AgentToolCallDaoManager(this);
}

class AgentToolCallDaoManager {
  final _$AgentToolCallDaoMixin _db;
  AgentToolCallDaoManager(this._db);
  $$WorkspacesTableTableManager get workspaces =>
      $$WorkspacesTableTableManager(_db.attachedDatabase, _db.workspaces);
  $$ConversationsTableTableManager get conversations =>
      $$ConversationsTableTableManager(_db.attachedDatabase, _db.conversations);
  $$AgentTasksTableTableManager get agentTasks =>
      $$AgentTasksTableTableManager(_db.attachedDatabase, _db.agentTasks);
  $$AgentToolCallsTableTableManager get agentToolCalls =>
      $$AgentToolCallsTableTableManager(
        _db.attachedDatabase,
        _db.agentToolCalls,
      );
}
