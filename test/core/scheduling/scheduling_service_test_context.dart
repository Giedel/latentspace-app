import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/scheduling/scheduling_service.dart';
import 'package:uuid/data.dart';
import 'package:uuid/uuid.dart';

import '../../helpers/test_database.dart';

/// Deterministic UUIDs so tests can assert exact ids.
class SequenceUuid extends Uuid {
  int _next = 0;

  @override
  String v4({Map<String, dynamic>? options, V4Options? config}) =>
      'id-${++_next}';
}

late AppDatabase database;
late SchedulingService service;
late DateTime now;

/// When the test items happen, the day after [now].
final DateTime base = DateTime.utc(2026, 1, 1, 9);

/// Creates a fresh in-memory database and service for one test.
void setUpSchedulingService() {
  database = createTestDatabase();
  now = DateTime.utc(2025, 12, 31, 12);
  service = SchedulingService(
    events: database.scheduleEventDao,
    reminders: database.reminderDao,
    todos: database.todoItemDao,
    uuid: SequenceUuid(),
    clock: () => now,
  );
}
