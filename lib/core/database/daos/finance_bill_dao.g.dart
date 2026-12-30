// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'finance_bill_dao.dart';

// ignore_for_file: type=lint
mixin _$FinanceBillDaoMixin on DatabaseAccessor<AppDatabase> {
  $FinanceCategoriesTable get financeCategories =>
      attachedDatabase.financeCategories;
  $FinanceBillsTable get financeBills => attachedDatabase.financeBills;
  FinanceBillDaoManager get managers => FinanceBillDaoManager(this);
}

class FinanceBillDaoManager {
  final _$FinanceBillDaoMixin _db;
  FinanceBillDaoManager(this._db);
  $$FinanceCategoriesTableTableManager get financeCategories =>
      $$FinanceCategoriesTableTableManager(
        _db.attachedDatabase,
        _db.financeCategories,
      );
  $$FinanceBillsTableTableManager get financeBills =>
      $$FinanceBillsTableTableManager(_db.attachedDatabase, _db.financeBills);
}
