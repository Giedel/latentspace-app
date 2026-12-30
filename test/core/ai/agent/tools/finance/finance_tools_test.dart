import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/tools/finance/finance_tools.dart';
import 'package:latentspace/core/ai/agent/tools/tool_reversibility.dart';

import 'finance_tool_test_context.dart';

const _readToolNames = [
  'list_finance_categories',
  'list_transactions',
  'summarize_spending',
  'list_budgets',
  'list_bills',
  'list_goals',
];

const _writeToolNames = [
  'create_transaction',
  'update_transaction',
  'delete_transaction',
  'create_budget',
  'update_budget',
  'delete_budget',
  'create_category',
  'update_category',
  'delete_category',
  'create_bill',
  'update_bill',
  'pay_bill',
  'delete_bill',
  'create_goal',
  'update_goal',
  'add_to_goal',
  'delete_goal',
];

void main() {
  setUp(setUpFinanceTools);
  tearDown(tearDownFinanceTools);

  test('createFinanceTools exposes six safe reads and seventeen writes', () {
    final tools = createFinanceTools(service);
    final byName = {for (final tool in tools) tool.name: tool};

    expect(
      byName.keys,
      unorderedEquals([..._readToolNames, ..._writeToolNames]),
    );
    for (final name in _readToolNames) {
      expect(byName[name]!.risk, ToolRisk.safe, reason: name);
      expect(
        byName[name]!.reversibility,
        ToolReversibility.noSideEffects,
        reason: name,
      );
    }
    for (final name in _writeToolNames) {
      expect(
        byName[name]!.risk,
        name.startsWith('delete_') ? ToolRisk.destructive : ToolRisk.change,
        reason: name,
      );
      expect(
        byName[name]!.reversibility,
        isNot(ToolReversibility.noSideEffects),
        reason: name,
      );
    }
    for (final tool in tools) {
      expect(
        tool.availability.requiredCapabilities,
        isEmpty,
        reason: tool.name,
      );
      expect(
        tool.parameterSchema['additionalProperties'],
        isFalse,
        reason: tool.name,
      );
    }
  });

  test('finance tools import no DAO, database handle or SQL layer', () {
    final files = Directory('lib/core/ai/agent/tools/finance')
        .listSync()
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .toList();
    expect(files, isNotEmpty);

    const allowedRowTypes = {
      'FinanceBill',
      'FinanceBudget',
      'FinanceCategory',
      'FinanceGoal',
      'FinanceTransaction',
    };

    for (final file in files) {
      final source = file.readAsStringSync();
      // Imports may span several lines, so directives are split on their
      // terminating semicolon and normalized to one line each.
      final imports = source
          .split(';')
          .map((part) => part.trim().replaceAll(RegExp(r'\s+'), ' '))
          .where(
            (part) => part.startsWith('import ') || part.startsWith('export '),
          )
          .toList();

      expect(source, isNot(contains('debugPrint')), reason: file.path);
      expect(source, isNot(contains('print(')), reason: file.path);
      expect(source, isNot(contains('customStatement')), reason: file.path);

      for (final line in imports) {
        expect(line, isNot(contains('package:drift')), reason: file.path);
        expect(line, isNot(contains('package:sqlite')), reason: file.path);
        expect(line, isNot(contains('/daos/')), reason: file.path);
        expect(line, isNot(contains('repositories')), reason: file.path);

        if (!line.contains('app_database.dart')) continue;
        expect(
          line,
          contains(' show '),
          reason: '${file.path}: import only row types',
        );
        final shown = line
            .substring(line.indexOf(' show ') + ' show '.length)
            .replaceAll(';', '')
            .split(',')
            .map((name) => name.trim());
        expect(
          allowedRowTypes.containsAll(shown),
          isTrue,
          reason: '${file.path}: $line',
        );
      }
    }
  });
}
