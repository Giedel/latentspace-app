import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../ai/agent/agent_status.dart';
import '../app_database.dart';
import '../daos/agent_event_dao.dart';

/// Appends and reads real activity events for agent tasks.
class AgentEventRepository {
  AgentEventRepository(this._dao, {Uuid? uuid}) : _uuid = uuid ?? const Uuid();

  final AgentEventDao _dao;
  final Uuid _uuid;

  /// Appends one observable milestone and returns its id.
  ///
  /// The sequence number is assigned inside a transaction so ordering is stable
  /// per task attempt. Token streams and reasoning must never be logged here.
  Future<String> append({
    required String taskId,
    required int attemptNumber,
    required String eventType,
    required String description,
    String status = AgentEventStatus.running,
    String? toolCallId,
    String? metadataJson,
    String? id,
    DateTime? startedAt,
    DateTime? completedAt,
  }) {
    final eventId = id ?? _uuid.v4();
    final timestamp = startedAt ?? DateTime.now();
    return _dao.transaction(() async {
      final sequence = await _dao.nextSequence(taskId, attemptNumber);
      await _dao.insertEvent(
        AgentEventsCompanion.insert(
          id: eventId,
          taskId: taskId,
          attemptNumber: Value(attemptNumber),
          sequence: sequence,
          eventType: eventType,
          description: description,
          status: Value(status),
          toolCallId: Value(toolCallId),
          metadataJson: Value(metadataJson),
          startedAt: timestamp,
          completedAt:
              completedAt == null ? const Value.absent() : Value(completedAt),
        ),
      );
      return eventId;
    });
  }

  Future<List<AgentEvent>> getForTask(String taskId, {int? attemptNumber}) =>
      _dao.getForTask(taskId, attemptNumber: attemptNumber);

  Stream<List<AgentEvent>> watchForTask(String taskId, {int? attemptNumber}) =>
      _dao.watchForTask(taskId, attemptNumber: attemptNumber);
}
