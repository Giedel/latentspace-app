import '../ai/agent/agent_status.dart';
import '../cancellation/cancellation_report_reader.dart';
import '../database/daos/agent_task_dao.dart';
import '../database/daos/domain_action_journal_dao.dart';
import '../database/daos/file_snapshot_dao.dart';
import '../filesystem/snapshot_presence_probe.dart';
import 'recovery_assessment.dart';

/// Read-only view of the recovery state left by interrupted agent tasks.
///
/// It only reads existing DAOs, the safe report reader, and the snapshot
/// presence probe. It never reverses or retries entries, deletes anything,
/// modifies tasks or messages, triggers cleanup, or creates files/directories.
class JournalRecoveryService {
  JournalRecoveryService({
    required DomainActionJournalDao journal,
    required AgentTaskDao tasks,
    required FileSnapshotDao snapshots,
    required CancellationReportReader reports,
    required SnapshotPresenceProbe snapshotProbe,
  }) : _journal = journal, // ignore: prefer_initializing_formals
       _tasks = tasks, // ignore: prefer_initializing_formals
       _snapshots = snapshots, // ignore: prefer_initializing_formals
       _reports = reports, // ignore: prefer_initializing_formals
       _snapshotProbe = snapshotProbe; // ignore: prefer_initializing_formals

  final DomainActionJournalDao _journal;
  final AgentTaskDao _tasks;
  final FileSnapshotDao _snapshots;
  final CancellationReportReader _reports;
  final SnapshotPresenceProbe _snapshotProbe;

  /// Assesses every task that still has journal entries, in entry order.
  Future<List<TaskRecoveryAssessment>> assessAll() async {
    final entries = await _journal.getByStatuses(JournalEntryStatus.all);
    final taskIds = <String>{for (final entry in entries) entry.taskId};
    final assessments = <TaskRecoveryAssessment>[];
    for (final taskId in taskIds) {
      final assessment = await assessTask(taskId);
      if (assessment != null) assessments.add(assessment);
    }
    return List<TaskRecoveryAssessment>.unmodifiable(assessments);
  }

  /// Assesses one task, or returns null for an empty task id.
  Future<TaskRecoveryAssessment?> assessTask(String taskId) async {
    final trimmed = taskId.trim();
    if (trimmed.isEmpty) return null;

    final task = await _tasks.findById(trimmed);
    final entries = await _journal.getForTask(trimmed);
    final snapshots = (await _snapshots.getForTask(trimmed))
        .where((snapshot) => snapshot.taskId == trimmed)
        .toList(growable: false);
    final reasons = await _reports.readForTask(trimmed);

    final counts = <String, int>{
      for (final status in JournalEntryStatus.all) status: 0,
    };
    for (final entry in entries) {
      counts[entry.status] = (counts[entry.status] ?? 0) + 1;
    }

    var missing = 0;
    var unknown = 0;
    var restored = 0;
    for (final snapshot in snapshots) {
      if (snapshot.restoredAt != null) {
        restored++;
        continue;
      }
      SnapshotPresence presence;
      try {
        presence = await _snapshotProbe.check(snapshot.snapshotPath);
      } catch (_) {
        presence = SnapshotPresence.unknown;
      }
      switch (presence) {
        case SnapshotPresence.present:
          break;
        case SnapshotPresence.missing:
          missing++;
        case SnapshotPresence.unknown:
          unknown++;
      }
    }

    return TaskRecoveryAssessment(
      taskId: trimmed,
      taskStatus: task?.status,
      entryCounts: counts,
      safeMessages: reasons.map((reason) => reason.message).toList(),
      unrestoredSnapshotRows: snapshots.length - restored,
      restoredSnapshotRows: restored,
      missingSnapshotFiles: missing,
      unknownSnapshotFiles: unknown,
    );
  }
}
