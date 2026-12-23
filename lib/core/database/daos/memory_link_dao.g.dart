// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'memory_link_dao.dart';

// ignore_for_file: type=lint
mixin _$MemoryLinkDaoMixin on DatabaseAccessor<AppDatabase> {
  $WorkspacesTable get workspaces => attachedDatabase.workspaces;
  $MemoryItemsTable get memoryItems => attachedDatabase.memoryItems;
  $MemoryLinksTable get memoryLinks => attachedDatabase.memoryLinks;
  MemoryLinkDaoManager get managers => MemoryLinkDaoManager(this);
}

class MemoryLinkDaoManager {
  final _$MemoryLinkDaoMixin _db;
  MemoryLinkDaoManager(this._db);
  $$WorkspacesTableTableManager get workspaces =>
      $$WorkspacesTableTableManager(_db.attachedDatabase, _db.workspaces);
  $$MemoryItemsTableTableManager get memoryItems =>
      $$MemoryItemsTableTableManager(_db.attachedDatabase, _db.memoryItems);
  $$MemoryLinksTableTableManager get memoryLinks =>
      $$MemoryLinksTableTableManager(_db.attachedDatabase, _db.memoryLinks);
}
