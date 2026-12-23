// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'memory_tag_dao.dart';

// ignore_for_file: type=lint
mixin _$MemoryTagDaoMixin on DatabaseAccessor<AppDatabase> {
  $WorkspacesTable get workspaces => attachedDatabase.workspaces;
  $MemoryItemsTable get memoryItems => attachedDatabase.memoryItems;
  $MemoryTagsTable get memoryTags => attachedDatabase.memoryTags;
  MemoryTagDaoManager get managers => MemoryTagDaoManager(this);
}

class MemoryTagDaoManager {
  final _$MemoryTagDaoMixin _db;
  MemoryTagDaoManager(this._db);
  $$WorkspacesTableTableManager get workspaces =>
      $$WorkspacesTableTableManager(_db.attachedDatabase, _db.workspaces);
  $$MemoryItemsTableTableManager get memoryItems =>
      $$MemoryItemsTableTableManager(_db.attachedDatabase, _db.memoryItems);
  $$MemoryTagsTableTableManager get memoryTags =>
      $$MemoryTagsTableTableManager(_db.attachedDatabase, _db.memoryTags);
}
