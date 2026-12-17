// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'agent_task_dao.dart';

// ignore_for_file: type=lint
mixin _$AgentTaskDaoMixin on DatabaseAccessor<AppDatabase> {
  $WorkspacesTable get workspaces => attachedDatabase.workspaces;
  $ConversationsTable get conversations => attachedDatabase.conversations;
  $AgentTasksTable get agentTasks => attachedDatabase.agentTasks;
  AgentTaskDaoManager get managers => AgentTaskDaoManager(this);
}

class AgentTaskDaoManager {
  final _$AgentTaskDaoMixin _db;
  AgentTaskDaoManager(this._db);
  $$WorkspacesTableTableManager get workspaces =>
      $$WorkspacesTableTableManager(_db.attachedDatabase, _db.workspaces);
  $$ConversationsTableTableManager get conversations =>
      $$ConversationsTableTableManager(_db.attachedDatabase, _db.conversations);
  $$AgentTasksTableTableManager get agentTasks =>
      $$AgentTasksTableTableManager(_db.attachedDatabase, _db.agentTasks);
}
