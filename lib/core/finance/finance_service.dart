import 'package:drift/drift.dart' show Value;
import 'package:sqlite3/sqlite3.dart' show SqliteException;
import 'package:uuid/uuid.dart';

import '../database/app_database.dart';
import '../database/daos/finance_bill_dao.dart';
import '../database/daos/finance_budget_dao.dart';
import '../database/daos/finance_category_dao.dart';
import '../database/daos/finance_goal_dao.dart';
import '../database/daos/finance_transaction_dao.dart';
import '../matching/word_matcher.dart';
import 'bill_schedule.dart';
import 'finance_errors.dart';
import 'finance_insights.dart';
import 'finance_summary.dart';
import 'money.dart';

part 'finance_service_bills.dart';
part 'finance_service_budgets.dart';
part 'finance_service_categories.dart';
part 'finance_service_core.dart';
part 'finance_service_goals.dart';
part 'finance_service_summary.dart';
part 'finance_service_transactions.dart';

/// Owns the finance business rules above the finance DAOs.
///
/// The service validates input, keeps money in integer minor units, stores
/// transaction dates as UTC midnight and computes summaries from stored rows.
/// Persistence stays in the finance DAOs; callers never touch the database directly.
///
/// The operations are grouped by domain into [_CategoryOperations],
/// [_TransactionOperations], [_BudgetOperations], [_BillOperations],
/// [_GoalOperations] and [_SummaryOperations], sharing the validation helpers of [_FinanceCore].
///
/// Every write shares one transaction with reading it back, so an error inside
/// an operation means that nothing was saved. A create operation takes an
/// optional id, so a caller that got an error can look up whether it was saved.
///
/// Invalid input and missing or soft-deleted targets fail with
/// [FinanceException] carrying a safe message, never a raw database error.
/// Reads return null or an empty list instead.
class FinanceService
    with
        _FinanceCore,
        _CategoryOperations,
        _TransactionOperations,
        _BudgetOperations,
        _BillOperations,
        _GoalOperations,
        _SummaryOperations {
  FinanceService({
    required FinanceCategoryDao categories,
    required FinanceTransactionDao transactions,
    required FinanceBudgetDao budgets,
    Uuid? uuid,
    DateTime Function()? clock,
  }) : _categories = categories, // ignore: prefer_initializing_formals
       _transactions = transactions, // ignore: prefer_initializing_formals
       _budgets = budgets, // ignore: prefer_initializing_formals
       _bills = budgets.attachedDatabase.financeBillDao,
       _goals = budgets.attachedDatabase.financeGoalDao,
       _uuid = uuid ?? const Uuid(),
       _clock = clock ?? DateTime.now;

  /// The longest accepted category name.
  static const int maxCategoryNameLength = 100;

  /// The longest accepted name of a bill or goal.
  static const int maxNameLength = 100;

  /// The longest accepted transaction note.
  static const int maxNoteLength = 500;

  /// The largest accepted amount, in minor units.
  ///
  /// The bound keeps every stored amount far from the 64-bit integer limit,
  /// so summary sums cannot wrap for realistic data volumes.
  static const int maxAmountMinor = 900000000000000;

  /// The largest accepted read limit.
  static const int maxLimit = 500;

  /// The read limit used when the caller does not choose one.
  static const int defaultLimit = 100;

  @override
  final FinanceCategoryDao _categories;
  @override
  final FinanceTransactionDao _transactions;
  @override
  final FinanceBudgetDao _budgets;
  @override
  final FinanceBillDao _bills;
  @override
  final FinanceGoalDao _goals;
  @override
  final Uuid _uuid;
  @override
  final DateTime Function() _clock;
}
