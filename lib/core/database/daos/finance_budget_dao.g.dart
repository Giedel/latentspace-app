// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'finance_budget_dao.dart';

// ignore_for_file: type=lint
mixin _$FinanceBudgetDaoMixin on DatabaseAccessor<AppDatabase> {
  $FinanceCategoriesTable get financeCategories =>
      attachedDatabase.financeCategories;
  $FinanceBudgetsTable get financeBudgets => attachedDatabase.financeBudgets;
  FinanceBudgetDaoManager get managers => FinanceBudgetDaoManager(this);
}

class FinanceBudgetDaoManager {
  final _$FinanceBudgetDaoMixin _db;
  FinanceBudgetDaoManager(this._db);
  $$FinanceCategoriesTableTableManager get financeCategories =>
      $$FinanceCategoriesTableTableManager(
        _db.attachedDatabase,
        _db.financeCategories,
      );
  $$FinanceBudgetsTableTableManager get financeBudgets =>
      $$FinanceBudgetsTableTableManager(
        _db.attachedDatabase,
        _db.financeBudgets,
      );
}
