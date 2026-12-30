// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'finance_goal_dao.dart';

// ignore_for_file: type=lint
mixin _$FinanceGoalDaoMixin on DatabaseAccessor<AppDatabase> {
  $FinanceGoalsTable get financeGoals => attachedDatabase.financeGoals;
  FinanceGoalDaoManager get managers => FinanceGoalDaoManager(this);
}

class FinanceGoalDaoManager {
  final _$FinanceGoalDaoMixin _db;
  FinanceGoalDaoManager(this._db);
  $$FinanceGoalsTableTableManager get financeGoals =>
      $$FinanceGoalsTableTableManager(_db.attachedDatabase, _db.financeGoals);
}
