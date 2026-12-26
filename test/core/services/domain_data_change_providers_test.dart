import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/memory/memory_models.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/finances/providers/finance_providers.dart';
import 'package:latentspace/features/library/providers/library_providers.dart';
import 'package:latentspace/features/memory/providers/memory_providers.dart';
import 'package:latentspace/features/planner/providers/planner_providers.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late ProviderContainer container;

  setUp(() {
    database = createTestDatabase();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        financeClockProvider.overrideWithValue(() => DateTime(2026, 12, 22)),
        plannerClockProvider.overrideWithValue(() => DateTime(2026, 12, 22)),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await database.close();
  });

  test(
    'external notes mutation refreshes the mounted Library provider',
    () async {
      final provider = container.listen(activeNotesProvider, (_, _) {});
      expect(await container.read(activeNotesProvider.future), isEmpty);

      await container
          .read(notesServiceProvider)
          .createNote(title: 'External', content: 'Created by agent');
      await pumpEventQueue(times: 20);

      expect(
        (await container.read(activeNotesProvider.future)).map((n) => n.title),
        contains('External'),
      );
      provider.close();
    },
  );

  test(
    'external planner mutation refreshes the mounted Planner provider',
    () async {
      final provider = container.listen(plannerAgendaProvider, (_, _) {});
      expect(
        await container.read(plannerAgendaProvider.future),
        isA<PlannerAgendaData>(),
      );

      await container
          .read(schedulingServiceProvider)
          .createTodo(
            title: 'External todo',
            dueAt: DateTime.utc(2026, 12, 27),
          );
      await pumpEventQueue(times: 20);

      final agenda = await container.read(plannerAgendaProvider.future);
      expect(agenda.undatedTodos, isEmpty);
      expect(
        agenda.upcoming.map((item) => item.title),
        contains('External todo'),
      );
      provider.close();
    },
  );

  test(
    'external finance mutation refreshes the mounted Finance provider',
    () async {
      final provider = container.listen(financeMonthDataProvider, (_, _) {});
      expect(await container.read(financeMonthDataProvider.future), isNotNull);

      await container
          .read(financeServiceProvider)
          .createCategory(name: 'External category', kind: 'expense');
      await pumpEventQueue(times: 20);

      final month = await container.read(financeMonthDataProvider.future);
      expect(
        month.categories.map((category) => category.name),
        contains('External category'),
      );
      provider.close();
    },
  );

  test(
    'external memory mutation refreshes the mounted Memory provider',
    () async {
      final provider = container.listen(memoriesListProvider, (_, _) {});
      expect(await container.read(memoriesListProvider.future), isEmpty);

      await container
          .read(memoryServiceProvider)
          .contribute(
            MemoryContribution(
              value: 'External memory',
              kind: MemoryKind.preference,
              origin: MemoryOrigin.agent,
              sensitivity: MemorySensitivity.normal,
              source: const MemorySource(
                type: MemorySourceType.user,
                label: 'User',
              ),
            ),
          );
      await pumpEventQueue(times: 20);

      expect(
        (await container.read(memoriesListProvider.future))
            .map((hit) => hit.item.value),
        contains('External memory'),
      );
      provider.close();
    },
  );
}
