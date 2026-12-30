// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'reminder_dao.dart';

// ignore_for_file: type=lint
mixin _$ReminderDaoMixin on DatabaseAccessor<AppDatabase> {
  $ScheduleEventsTable get scheduleEvents => attachedDatabase.scheduleEvents;
  $TodoListsTable get todoLists => attachedDatabase.todoLists;
  $TodoItemsTable get todoItems => attachedDatabase.todoItems;
  $RemindersTable get reminders => attachedDatabase.reminders;
  ReminderDaoManager get managers => ReminderDaoManager(this);
}

class ReminderDaoManager {
  final _$ReminderDaoMixin _db;
  ReminderDaoManager(this._db);
  $$ScheduleEventsTableTableManager get scheduleEvents =>
      $$ScheduleEventsTableTableManager(
        _db.attachedDatabase,
        _db.scheduleEvents,
      );
  $$TodoListsTableTableManager get todoLists =>
      $$TodoListsTableTableManager(_db.attachedDatabase, _db.todoLists);
  $$TodoItemsTableTableManager get todoItems =>
      $$TodoItemsTableTableManager(_db.attachedDatabase, _db.todoItems);
  $$RemindersTableTableManager get reminders =>
      $$RemindersTableTableManager(_db.attachedDatabase, _db.reminders);
}
