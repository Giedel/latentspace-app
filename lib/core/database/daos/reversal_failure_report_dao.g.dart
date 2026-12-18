// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'reversal_failure_report_dao.dart';

// ignore_for_file: type=lint
mixin _$ReversalFailureReportDaoMixin on DatabaseAccessor<AppDatabase> {
  $ReversalFailureReportsTable get reversalFailureReports =>
      attachedDatabase.reversalFailureReports;
  ReversalFailureReportDaoManager get managers =>
      ReversalFailureReportDaoManager(this);
}

class ReversalFailureReportDaoManager {
  final _$ReversalFailureReportDaoMixin _db;
  ReversalFailureReportDaoManager(this._db);
  $$ReversalFailureReportsTableTableManager get reversalFailureReports =>
      $$ReversalFailureReportsTableTableManager(
        _db.attachedDatabase,
        _db.reversalFailureReports,
      );
}
