// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'schedule_event_dao.dart';

// ignore_for_file: type=lint
mixin _$ScheduleEventDaoMixin on DatabaseAccessor<AppDatabase> {
  $ScheduleEventsTable get scheduleEvents => attachedDatabase.scheduleEvents;
  ScheduleEventDaoManager get managers => ScheduleEventDaoManager(this);
}

class ScheduleEventDaoManager {
  final _$ScheduleEventDaoMixin _db;
  ScheduleEventDaoManager(this._db);
  $$ScheduleEventsTableTableManager get scheduleEvents =>
      $$ScheduleEventsTableTableManager(
        _db.attachedDatabase,
        _db.scheduleEvents,
      );
}
