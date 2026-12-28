import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/finances/providers/finance_providers.dart';
import 'package:latentspace/features/library/providers/library_providers.dart';
import 'package:latentspace/features/memory/providers/memory_providers.dart';
import 'package:latentspace/features/planner/providers/planner_providers.dart';

import '../../helpers/test_database.dart';

/// Tabs stay open in the background, so an open screen must notice changes the
/// assistant makes through its tools.
void main() {
  late AppDatabase database;
  late ProviderContainer container;

  setUp(() {
    database = createTestDatabase();
    container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(database)],
    );
  });

  tearDown(() async {
    container.dispose();
    await database.close();
  });

  Future<void> run(String tool, Map<String, Object?> arguments) async {
    final registry = container.read(toolRegistryProvider);
    await registry.all
        .firstWhere((candidate) => candidate.name == tool)
        .execute(const ToolContext(), arguments);
  }

  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(done(), isTrue, reason: 'The open screen did not update');
  }

  test('an open Library shows a note the assistant created', () async {
    container.listen(activeNotesProvider, (_, _) {});
    expect(await container.read(activeNotesProvider.future), isEmpty);
    await container
        .read(notesServiceProvider)
        .createNote(title: 'Trip', content: 'Pack');
    await until(() => container.read(activeNotesProvider).value?.length == 1);
  });

  test('an open Finances shows an expense the assistant created', () async {
    container.listen(financeMonthDataProvider, (_, _) {});
    container.listen(financeCategoriesProvider, (_, _) {});
    final before = await container.read(financeMonthDataProvider.future);
    expect(before.transactions, isEmpty);
    final categories = await container.read(financeCategoriesProvider.future);
    await run('create_transaction', {
      'kind': 'expense',
      'amount_minor': 1250,
      'currency': 'USD',
      'occurred_at': DateTime.now().toIso8601String().substring(0, 10),
    });
    await run('create_category', {'name': 'Zoo', 'kind': 'expense'});
    await until(
      () =>
          container.read(financeMonthDataProvider).value?.transactions.length ==
              1 &&
          container.read(financeCategoriesProvider).value?.length ==
              categories.length + 1,
    );
  });

  test('an open Planner shows a to-do the assistant created', () async {
    container.listen(plannerAgendaProvider, (_, _) {});
    await container.read(plannerAgendaProvider.future);
    final before = container.read(plannerAgendaProvider).value;
    await run('create_todo', {'title': 'Water plants'});
    await until(
      () =>
          !identical(container.read(plannerAgendaProvider).value, before) &&
          !container.read(plannerAgendaProvider).isLoading,
    );
  });

  test(
    'an open Memory page shows a saved memory, without reload loops',
    () async {
      var updates = 0;
      container.listen(memoriesListProvider, (_, _) => updates++);
      expect(await container.read(memoriesListProvider.future), isEmpty);
      await run('save_memory', {'value': 'Likes tea', 'kind': 'preference'});
      await until(
        () => container.read(memoriesListProvider).value?.length == 1,
      );
      final settled = updates;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(updates, lessThanOrEqualTo(settled + 2));
    },
  );
}
