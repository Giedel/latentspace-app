// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'memory_event_dao.dart';

// ignore_for_file: type=lint
mixin _$MemoryEventDaoMixin on DatabaseAccessor<AppDatabase> {
  $WorkspacesTable get workspaces => attachedDatabase.workspaces;
  $MemoryItemsTable get memoryItems => attachedDatabase.memoryItems;
  $MemoryEventsTable get memoryEvents => attachedDatabase.memoryEvents;
  MemoryEventDaoManager get managers => MemoryEventDaoManager(this);
}

class MemoryEventDaoManager {
  final _$MemoryEventDaoMixin _db;
  MemoryEventDaoManager(this._db);
  $$WorkspacesTableTableManager get workspaces =>
      $$WorkspacesTableTableManager(_db.attachedDatabase, _db.workspaces);
  $$MemoryItemsTableTableManager get memoryItems =>
      $$MemoryItemsTableTableManager(_db.attachedDatabase, _db.memoryItems);
  $$MemoryEventsTableTableManager get memoryEvents =>
      $$MemoryEventsTableTableManager(_db.attachedDatabase, _db.memoryEvents);
}
