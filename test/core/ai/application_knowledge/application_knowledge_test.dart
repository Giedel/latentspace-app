import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/application_knowledge/application_knowledge_catalog.dart';
import 'package:latentspace/core/ai/application_knowledge/application_knowledge_models.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/shell/models/shell_destination.dart';

import '../../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() {
    db = createTestDatabase();
    container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Iterable<String> allCatalogStrings() sync* {
    for (final destination in ApplicationKnowledgeCatalog.destinations) {
      yield destination.label;
    }
    for (final area in ApplicationKnowledgeCatalog.areas) {
      yield area.label;
      yield area.purpose;
      yield* area.aliases;
      yield* area.limitations;
    }
    for (final relationship in ApplicationKnowledgeCatalog.relationships) {
      yield relationship.summary;
      yield relationship.limitation;
    }
  }

  group('ApplicationKnowledgeCatalog', () {
    test('exposes all approved navigation destinations', () {
      final ids = ApplicationKnowledgeCatalog.destinations
          .map((destination) => destination.id)
          .toSet();
      expect(ids, {
        ApplicationDestinationId.home,
        ApplicationDestinationId.calendar,
        ApplicationDestinationId.notes,
        ApplicationDestinationId.todos,
        ApplicationDestinationId.finances,
        ApplicationDestinationId.settings,
        ApplicationDestinationId.memory,
        ApplicationDestinationId.taskHistory,
        ApplicationDestinationId.taskDetail,
      });

      final primary = ApplicationKnowledgeCatalog.destinations
          .where((destination) => destination.isPrimaryTab)
          .map((destination) => destination.id.name)
          .toSet();
      expect(
        primary,
        ShellDestination.values.map((destination) => destination.name).toSet(),
      );

      final taskDetail = ApplicationKnowledgeCatalog.destinations.singleWhere(
        (destination) => destination.id == ApplicationDestinationId.taskDetail,
      );
      expect(taskDetail.requiresTaskId, isTrue);
      expect(
        ApplicationKnowledgeCatalog.destinations
            .where(
              (destination) =>
                  destination.id != ApplicationDestinationId.taskDetail,
            )
            .every((destination) => !destination.requiresTaskId),
        isTrue,
      );
    });

    test('every tool belongs to an area the assistant can use', () {
      final used = {
        for (final tool in container.read(toolRegistryProvider).all)
          tool.behavior.area,
      };
      final open = {
        for (final area in ApplicationKnowledgeCatalog.areas)
          if (area.access == ApplicationAreaAccess.assistant) area.id,
      };
      expect(used, open);
    });

    test('tells apart what only the user can use and what does not exist', () {
      Set<ApplicationAreaId> having(ApplicationAreaAccess access) => {
        for (final area in ApplicationKnowledgeCatalog.areas)
          if (area.access == access) area.id,
      };
      expect(having(ApplicationAreaAccess.userOnly), {
        ApplicationAreaId.home,
        ApplicationAreaId.settings,
        ApplicationAreaId.taskHistory,
        ApplicationAreaId.taskDetail,
      });
      expect(having(ApplicationAreaAccess.unavailable), {
        ApplicationAreaId.projects,
      });
      expect(
        ApplicationKnowledgeCatalog.destinations.any(
          (destination) => destination.areaId == ApplicationAreaId.projects,
        ),
        isFalse,
      );
      for (final name in allCatalogStrings()) {
        final lower = name.toLowerCase();
        expect(lower.contains('runtime test'), isFalse);
        expect(lower.contains('ai runtime'), isFalse);
      }
    });

    test('contains no source code, paths, secrets, or dump markers', () {
      for (final text in allCatalogStrings()) {
        expect(text.contains('lib/'), isFalse, reason: text);
        expect(text.contains('.dart'), isFalse, reason: text);
        expect(text.contains('```'), isFalse, reason: text);
        expect(text.contains('SELECT '), isFalse, reason: text);
        expect(text.toLowerCase().contains('api key'), isFalse, reason: text);
        expect(text.toLowerCase().contains('password'), isFalse, reason: text);
      }
    });

    test(
      'verified relationships match actual schema fields and services',
      () async {
        final columns = <String, Set<String>>{};
        for (final table in [
          'reminders',
          'finance_transactions',
          'finance_budgets',
          'notes',
          'memory_items',
          'memory_links',
          'agent_tasks',
          'agent_events',
        ]) {
          final rows = await db.customSelect('PRAGMA table_info($table)').get();
          columns[table] = rows.map((row) => row.read<String>('name')).toSet();
        }

        expect(columns['reminders'], containsAll({'event_id', 'todo_id'}));
        expect(columns['finance_transactions'], contains('category_id'));
        expect(columns['finance_budgets'], contains('category_id'));
        expect(columns['notes'], isNot(contains('memory_id')));
        expect(
          columns['memory_items'],
          containsAll({'source_type', 'source_id'}),
        );
        expect(
          columns['memory_links'],
          containsAll({'target_type', 'target_id', 'relationship'}),
        );
        expect(
          columns['agent_tasks'],
          containsAll({'conversation_id', 'workspace_id', 'workspace_label'}),
        );
        expect(columns['agent_events'], contains('task_id'));

        final relationshipIds = ApplicationKnowledgeCatalog.relationships
            .map((relationship) => relationship.id)
            .toSet();
        expect(
          relationshipIds,
          containsAll({
            'scheduling_reminders_to_parents',
            'finance_transactions_and_budgets_to_categories',
            'notes_to_memory_source_links',
            'agent_tasks_to_execution_history',
          }),
        );
        final notesMemory = ApplicationKnowledgeCatalog.relationships
            .singleWhere(
              (relationship) =>
                  relationship.id == 'notes_to_memory_source_links',
            );
        expect(notesMemory.limitation.toLowerCase(), contains('no automatic'));
        expect(notesMemory.limitation.toLowerCase(), contains('generic'));
      },
    );
  });
}
