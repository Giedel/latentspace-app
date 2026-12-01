import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables/agent_events_table.dart';

part 'agent_event_dao.g.dart';

@DriftAccessor(tables: [AgentEvents])
class AgentEventDao extends DatabaseAccessor<AppDatabase>
    with _$AgentEventDaoMixin {
  AgentEventDao(super.db);

  Future<void> insertEvent(AgentEventsCompanion event) {
    return into(agentEvents).insert(event);
  }

  Future<List<AgentEvent>> getForTask(String taskId, {int? attemptNumber}) {
    final query = select(agentEvents)
      ..where((t) => t.taskId.equals(taskId))
      ..orderBy([
        (t) => OrderingTerm.asc(t.attemptNumber),
        (t) => OrderingTerm.asc(t.sequence),
      ]);
    if (attemptNumber != null) {
      query.where((t) => t.attemptNumber.equals(attemptNumber));
    }
    return query.get();
  }

  Stream<List<AgentEvent>> watchForTask(String taskId, {int? attemptNumber}) {
    final query = select(agentEvents)
      ..where((t) => t.taskId.equals(taskId))
      ..orderBy([
        (t) => OrderingTerm.asc(t.attemptNumber),
        (t) => OrderingTerm.asc(t.sequence),
      ]);
    if (attemptNumber != null) {
      query.where((t) => t.attemptNumber.equals(attemptNumber));
    }
    return query.watch();
  }

  /// Returns the next sequence number for a task attempt.
  Future<int> nextSequence(String taskId, int attemptNumber) async {
    final maxSequence = agentEvents.sequence.max();
    final query = selectOnly(agentEvents)
      ..addColumns([maxSequence])
      ..where(
        agentEvents.taskId.equals(taskId) &
            agentEvents.attemptNumber.equals(attemptNumber),
      );
    final row = await query.getSingle();
    return (row.read(maxSequence) ?? 0) + 1;
  }
}
