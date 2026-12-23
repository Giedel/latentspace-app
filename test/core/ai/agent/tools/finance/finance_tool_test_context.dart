import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/finance/finance_tools.dart';
import 'package:latentspace/core/ai/agent/tools/tool_executor.dart';
import 'package:latentspace/core/ai/agent/tools/tool_permissions.dart';
import 'package:latentspace/core/ai/agent/tools/tool_registry.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/finance/finance_service.dart';

import '../../../../../helpers/test_database.dart';

late AppDatabase database;
late FinanceService service;
late DateTime now;

/// Creates a fresh in-memory database and finance service for one test.
///
/// The app database seeds default finance rows, so they are removed to give
/// each test a known empty finance state.
Future<void> setUpFinanceTools() async {
  database = createTestDatabase();
  await database.customStatement('DELETE FROM finance_transactions');
  await database.customStatement('DELETE FROM finance_budgets');
  await database.customStatement('DELETE FROM finance_categories');
  now = DateTime.utc(2026, 1, 15, 12);
  service = FinanceService(
    categories: database.financeCategoryDao,
    transactions: database.financeTransactionDao,
    budgets: database.financeBudgetDao,
    clock: () => now,
  );
}

Future<void> tearDownFinanceTools() => database.close();

/// An executor over every Finance tool with the production default policy.
ToolExecutor financeExecutor({ToolPermissionPolicy? policy}) {
  final registry = ToolRegistry();
  for (final tool in createFinanceTools(service)) {
    registry.register(tool);
  }
  return ToolExecutor(
    registry: registry,
    policy: policy ?? const ToolPermissionPolicy(),
  );
}

/// Matches a tool failure whether the tool throws synchronously or returns a
/// failed future.
Future<void> expectToolError(
  Future<ToolResult> Function() call,
  Matcher matcher,
) => expectLater(Future.sync(call), matcher);
