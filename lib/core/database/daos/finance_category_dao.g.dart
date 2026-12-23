// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'finance_category_dao.dart';

// ignore_for_file: type=lint
mixin _$FinanceCategoryDaoMixin on DatabaseAccessor<AppDatabase> {
  $FinanceCategoriesTable get financeCategories =>
      attachedDatabase.financeCategories;
  FinanceCategoryDaoManager get managers => FinanceCategoryDaoManager(this);
}

class FinanceCategoryDaoManager {
  final _$FinanceCategoryDaoMixin _db;
  FinanceCategoryDaoManager(this._db);
  $$FinanceCategoriesTableTableManager get financeCategories =>
      $$FinanceCategoriesTableTableManager(
        _db.attachedDatabase,
        _db.financeCategories,
      );
}
