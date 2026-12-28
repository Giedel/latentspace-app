import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/tools/tool_reversibility.dart';
import 'package:latentspace/core/ai/application_knowledge/application_knowledge_catalog.dart';
import 'package:latentspace/core/ai/application_knowledge/application_knowledge_models.dart';
import 'package:latentspace/core/ai/application_knowledge/application_knowledge_retriever.dart';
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
      for (final operation in area.operations) {
        yield operation.id;
        yield operation.description;
        if (operation.permissionNote != null) yield operation.permissionNote!;
      }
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
        ApplicationDestinationId.planner,
        ApplicationDestinationId.library,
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

    test('operations match the production registry and real permission risks', () {
      final registry = container.read(toolRegistryProvider);
      final catalogTools = <String>{};
      for (final area in ApplicationKnowledgeCatalog.areas) {
        for (final operation in area.operations) {
          final toolName = operation.toolName;
          expect(
            toolName,
            isNotNull,
            reason: '${area.label} operation ${operation.id} needs a tool',
          );
          expect(
            catalogTools.add(toolName),
            isTrue,
            reason: 'Duplicate catalog binding for $toolName',
          );

          final tool = registry.find(toolName);
          expect(
            tool,
            isNotNull,
            reason: 'Catalog references missing tool $toolName',
          );
          final looksReadOnly =
              tool!.reversibility == ToolReversibility.noSideEffects;
          final expectsRead = operation.capabilityKinds.contains(
            ApplicationCapabilityKind.availableReadOperation,
          );
          final expectsWrite = operation.capabilityKinds.contains(
            ApplicationCapabilityKind.availableWriteOperation,
          );
          final expectsNavigation = operation.capabilityKinds.contains(
            ApplicationCapabilityKind.availableNavigationOperation,
          );
          expect(
            [
                  expectsRead,
                  expectsWrite,
                  expectsNavigation,
                ].where((value) => value).length ==
                1,
            isTrue,
            reason:
                '${operation.id} must be exactly one of read, write, or navigation',
          );
          expect(
            expectsRead || expectsNavigation,
            looksReadOnly,
            reason:
                '${operation.id} read/navigation must match tool reversibility',
          );

          if (tool.risk == ToolRisk.safe || tool.risk == ToolRisk.change) {
            expect(
              operation.capabilityKinds,
              isNot(
                contains(ApplicationCapabilityKind.permissionRequiredOperation),
              ),
            );
            expect(
              operation.permissionRequirement,
              ApplicationPermissionRequirement.standardPolicy,
            );
          } else if (tool.risk == ToolRisk.destructive) {
            expect(
              operation.capabilityKinds,
              contains(ApplicationCapabilityKind.permissionRequiredOperation),
            );
            expect(
              operation.permissionRequirement,
              ApplicationPermissionRequirement.userApprovalRequired,
            );
          } else {
            expect(
              operation.capabilityKinds,
              contains(ApplicationCapabilityKind.permissionRequiredOperation),
            );
            expect(
              operation.permissionRequirement,
              ApplicationPermissionRequirement.internetApprovalRequired,
            );
          }
        }
      }

      expect(
        catalogTools,
        registry.all.map((tool) => tool.name).toSet(),
        reason: 'Every registered agent tool must be described in the catalog',
      );
    });

    test(
      'distinguishes UI-only, unavailable, and permission-required features',
      () {
        ApplicationArea area(ApplicationAreaId id) =>
            ApplicationKnowledgeCatalog.areas.singleWhere(
              (item) => item.id == id,
            );

        for (final id in [
          ApplicationAreaId.home,
          ApplicationAreaId.settings,
          ApplicationAreaId.taskHistory,
          ApplicationAreaId.taskDetail,
        ]) {
          final entry = area(id);
          expect(
            entry.capabilityKinds,
            containsAll({
              ApplicationCapabilityKind.availableFeature,
              ApplicationCapabilityKind.uiOnlyFeature,
            }),
            reason: '$id must be UI-only with no assistant tools',
          );
          expect(entry.operations, isEmpty);
        }

        final projects = area(ApplicationAreaId.projects);
        expect(
          projects.capabilityKinds,
          contains(ApplicationCapabilityKind.unavailableFeature),
        );
        expect(projects.operations, isEmpty);
        expect(
          ApplicationKnowledgeCatalog.destinations.any(
            (destination) => destination.areaId == ApplicationAreaId.projects,
          ),
          isFalse,
        );

        final planner = area(ApplicationAreaId.planner);
        expect(planner.operations, isNotEmpty);
        expect(
          planner.operations
              .where(
                (operation) => operation.capabilityKinds.contains(
                  ApplicationCapabilityKind.availableWriteOperation,
                ),
              )
              .every(
                (operation) =>
                    operation.toolName!.startsWith('delete_') ==
                    (operation.permissionRequirement ==
                        ApplicationPermissionRequirement.userApprovalRequired),
              ),
          isTrue,
        );

        final research = area(ApplicationAreaId.research);
        expect(
          research.operations.every(
            (operation) =>
                operation.permissionRequirement ==
                ApplicationPermissionRequirement.internetApprovalRequired,
          ),
          isTrue,
        );

        for (final name in allCatalogStrings()) {
          final lower = name.toLowerCase();
          expect(lower.contains('runtime test'), isFalse);
          expect(lower.contains('ai runtime'), isFalse);
        }
      },
    );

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

  group('ApplicationKnowledgeRetriever', () {
    Set<String> allRegistryTools() => container
        .read(toolRegistryProvider)
        .all
        .map((tool) => tool.name)
        .toSet();

    test('selects relevant bounded areas and omits the full catalog', () {
      const retriever = ApplicationKnowledgeRetriever();
      final result = retriever.retrieve(
        query: 'How much did I spend at the grocery store this month?',
        availableTools: allRegistryTools(),
        currentDestination: ApplicationDestinationId.finances,
      );

      expect(
        result.areas.map((area) => area.id),
        contains(ApplicationAreaId.finances),
      );
      expect(
        result.areas.length,
        lessThan(ApplicationKnowledgeCatalog.areas.length),
      );
      expect(result.promptText, contains('Finances'));
      expect(result.promptText, contains('summarize_spending'));
      expect(result.promptText, isNot(contains('complete_todo')));
      expect(result.promptText.length, lessThanOrEqualTo(result.maxChars));
    });

    test('uses the current destination as bounded context', () {
      const retriever = ApplicationKnowledgeRetriever();
      final result = retriever.retrieve(
        query: 'What did I write here last week?',
        availableTools: allRegistryTools(),
        currentDestination: ApplicationDestinationId.library,
      );

      expect(result.currentDestination?.id, ApplicationDestinationId.library);
      expect(result.promptText, contains('Current page: Library'));
      expect(result.areas.first.id, ApplicationAreaId.library);
      expect(result.promptText.toLowerCase(), contains('reference only'));
    });

    test('reports Projects as unavailable without operations', () {
      const retriever = ApplicationKnowledgeRetriever();
      final result = retriever.retrieve(
        query: 'Open my projects and show project tasks',
        availableTools: allRegistryTools(),
      );

      final projects = result.areas
          .where((area) => area.id == ApplicationAreaId.projects)
          .toList();
      expect(projects, hasLength(1));
      expect(projects.single.operations, isEmpty);
      expect(result.promptText.toLowerCase(), contains('not available'));
    });

    test('filters operations by actually available tools', () {
      const retriever = ApplicationKnowledgeRetriever();
      final withoutFilesystem = retriever.retrieve(
        query: 'Read a file from my workspace notes',
        availableTools: allRegistryTools()
          ..removeAll({'read_file', 'search_files'}),
      );
      expect(withoutFilesystem.promptText, isNot(contains('read_file')));
      expect(withoutFilesystem.promptText, isNot(contains('search_files')));

      final withFilesystem = retriever.retrieve(
        query: 'Read a file from my workspace notes',
        availableTools: allRegistryTools(),
      );
      expect(withFilesystem.promptText, contains('read_file'));
    });

    test('bounds output and is deterministic for unrelated queries', () {
      const retriever = ApplicationKnowledgeRetriever();
      final result = retriever.retrieve(
        query: 'zzzz qqqq unrelatedtoken',
        availableTools: allRegistryTools(),
        maxAreas: 2,
        maxChars: 300,
      );
      expect(result.areas.length, lessThanOrEqualTo(2));
      expect(result.promptText.length, lessThanOrEqualTo(300));
      expect(result.promptText, isNot(contains('Scheduling')));
      expect(result.promptText, isNot(contains('Finances')));
    });

    test('includes only relevant verified relationships', () {
      const retriever = ApplicationKnowledgeRetriever();
      final result = retriever.retrieve(
        query: 'Delete a transaction category and check linked budgets',
        availableTools: allRegistryTools(),
        currentDestination: ApplicationDestinationId.finances,
      );
      expect(
        result.relationships.map((relationship) => relationship.id),
        contains('finance_transactions_and_budgets_to_categories'),
      );
      expect(
        result.relationships.map((relationship) => relationship.id),
        isNot(contains('scheduling_reminders_to_parents')),
      );
    });
  });
}
