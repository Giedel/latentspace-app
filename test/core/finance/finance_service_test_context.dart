import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/finance/finance_errors.dart';
import 'package:latentspace/core/finance/finance_service.dart';
import 'package:uuid/data.dart';
import 'package:uuid/uuid.dart';

import '../../helpers/test_database.dart';

/// Deterministic UUIDs so tests can assert exact ids.
class SequenceUuid extends Uuid {
  int _next = 0;

  @override
  String v4({Map<String, dynamic>? options, V4Options? config}) =>
      'id-${++_next}';
}

late AppDatabase database;
late FinanceService service;
late DateTime now;

final DateTime base = DateTime.utc(2026, 1, 15, 12);

/// Creates a fresh in-memory database and service for one test.
Future<void> setUpFinanceService() async {
  database = createTestDatabase();
  await database.customStatement('DELETE FROM finance_transactions');
  await database.customStatement('DELETE FROM finance_budgets');
  await database.customStatement('DELETE FROM finance_categories');
  now = base;
  service = FinanceService(
    categories: database.financeCategoryDao,
    transactions: database.financeTransactionDao,
    budgets: database.financeBudgetDao,
    uuid: SequenceUuid(),
    clock: () => now,
  );
}

/// Matches a typed finance failure with [code].
Matcher throwsFinance(FinanceErrorCode code) => throwsA(
  isA<FinanceException>().having((error) => error.code, 'code', code),
);
