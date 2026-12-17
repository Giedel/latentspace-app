// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'file_snapshot_dao.dart';

// ignore_for_file: type=lint
mixin _$FileSnapshotDaoMixin on DatabaseAccessor<AppDatabase> {
  $WorkspacesTable get workspaces => attachedDatabase.workspaces;
  $ConversationsTable get conversations => attachedDatabase.conversations;
  $AgentTasksTable get agentTasks => attachedDatabase.agentTasks;
  $FileSnapshotsTable get fileSnapshots => attachedDatabase.fileSnapshots;
  FileSnapshotDaoManager get managers => FileSnapshotDaoManager(this);
}

class FileSnapshotDaoManager {
  final _$FileSnapshotDaoMixin _db;
  FileSnapshotDaoManager(this._db);
  $$WorkspacesTableTableManager get workspaces =>
      $$WorkspacesTableTableManager(_db.attachedDatabase, _db.workspaces);
  $$ConversationsTableTableManager get conversations =>
      $$ConversationsTableTableManager(_db.attachedDatabase, _db.conversations);
  $$AgentTasksTableTableManager get agentTasks =>
      $$AgentTasksTableTableManager(_db.attachedDatabase, _db.agentTasks);
  $$FileSnapshotsTableTableManager get fileSnapshots =>
      $$FileSnapshotsTableTableManager(_db.attachedDatabase, _db.fileSnapshots);
}
