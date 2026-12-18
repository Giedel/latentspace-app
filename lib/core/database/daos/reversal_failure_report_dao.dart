import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables/reversal_failure_report_table.dart';

part 'reversal_failure_report_dao.g.dart';

/// Persistence access for minimal durable reversal failure reports.
///
/// Reports are deliberately independent of tasks and conversations so they
/// survive their deletion.
@DriftAccessor(tables: [ReversalFailureReports])
class ReversalFailureReportDao extends DatabaseAccessor<AppDatabase>
    with _$ReversalFailureReportDaoMixin {
  ReversalFailureReportDao(super.db);

  Future<void> insertReport(ReversalFailureReportsCompanion report) {
    return into(reversalFailureReports).insert(report);
  }

  Future<ReversalFailureReport?> findById(String id) {
    return (select(
      reversalFailureReports,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  Future<List<ReversalFailureReport>> getRecent({int limit = 20}) {
    return (select(reversalFailureReports)
          ..orderBy([
            (t) => OrderingTerm.desc(t.createdAt),
            (t) => OrderingTerm.asc(t.id),
          ])
          ..limit(limit))
        .get();
  }

  Future<List<ReversalFailureReport>> getForTask(String taskId) {
    return (select(reversalFailureReports)
          ..where((t) => t.taskId.equals(taskId))
          ..orderBy([
            (t) => OrderingTerm.desc(t.createdAt),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .get();
  }

  Future<int> markResolved(String id, DateTime resolvedAt) {
    return (update(
      reversalFailureReports,
    )..where((t) => t.id.equals(id))).write(
      ReversalFailureReportsCompanion(resolvedAt: Value(resolvedAt)),
    );
  }
}
