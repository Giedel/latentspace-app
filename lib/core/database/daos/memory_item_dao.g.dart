// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'memory_item_dao.dart';

// ignore_for_file: type=lint
mixin _$MemoryItemDaoMixin on DatabaseAccessor<AppDatabase> {
  $WorkspacesTable get workspaces => attachedDatabase.workspaces;
  $MemoryItemsTable get memoryItems => attachedDatabase.memoryItems;
  MemoryItemDaoManager get managers => MemoryItemDaoManager(this);
}

class MemoryItemDaoManager {
  final _$MemoryItemDaoMixin _db;
  MemoryItemDaoManager(this._db);
  $$WorkspacesTableTableManager get workspaces =>
      $$WorkspacesTableTableManager(_db.attachedDatabase, _db.workspaces);
  $$MemoryItemsTableTableManager get memoryItems =>
      $$MemoryItemsTableTableManager(_db.attachedDatabase, _db.memoryItems);
}
