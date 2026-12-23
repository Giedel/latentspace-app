// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'finance_transaction_dao.dart';

// ignore_for_file: type=lint
mixin _$FinanceTransactionDaoMixin on DatabaseAccessor<AppDatabase> {
  $FinanceCategoriesTable get financeCategories =>
      attachedDatabase.financeCategories;
  $FinanceTransactionsTable get financeTransactions =>
      attachedDatabase.financeTransactions;
  FinanceTransactionDaoManager get managers =>
      FinanceTransactionDaoManager(this);
}

class FinanceTransactionDaoManager {
  final _$FinanceTransactionDaoMixin _db;
  FinanceTransactionDaoManager(this._db);
  $$FinanceCategoriesTableTableManager get financeCategories =>
      $$FinanceCategoriesTableTableManager(
        _db.attachedDatabase,
        _db.financeCategories,
      );
  $$FinanceTransactionsTableTableManager get financeTransactions =>
      $$FinanceTransactionsTableTableManager(
        _db.attachedDatabase,
        _db.financeTransactions,
      );
}
