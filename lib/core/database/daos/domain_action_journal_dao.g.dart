// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'domain_action_journal_dao.dart';

// ignore_for_file: type=lint
mixin _$DomainActionJournalDaoMixin on DatabaseAccessor<AppDatabase> {
  $WorkspacesTable get workspaces => attachedDatabase.workspaces;
  $ConversationsTable get conversations => attachedDatabase.conversations;
  $AgentTasksTable get agentTasks => attachedDatabase.agentTasks;
  $DomainActionJournalTable get domainActionJournal =>
      attachedDatabase.domainActionJournal;
  DomainActionJournalDaoManager get managers =>
      DomainActionJournalDaoManager(this);
}

class DomainActionJournalDaoManager {
  final _$DomainActionJournalDaoMixin _db;
  DomainActionJournalDaoManager(this._db);
  $$WorkspacesTableTableManager get workspaces =>
      $$WorkspacesTableTableManager(_db.attachedDatabase, _db.workspaces);
  $$ConversationsTableTableManager get conversations =>
      $$ConversationsTableTableManager(_db.attachedDatabase, _db.conversations);
  $$AgentTasksTableTableManager get agentTasks =>
      $$AgentTasksTableTableManager(_db.attachedDatabase, _db.agentTasks);
  $$DomainActionJournalTableTableManager get domainActionJournal =>
      $$DomainActionJournalTableTableManager(
        _db.attachedDatabase,
        _db.domainActionJournal,
      );
}
