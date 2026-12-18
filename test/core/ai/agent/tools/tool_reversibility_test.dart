import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/tools/notes/notes_tools.dart';
import 'package:latentspace/core/ai/agent/tools/tool_registry.dart';
import 'package:latentspace/core/ai/agent/tools/tool_registry_factory.dart';
import 'package:latentspace/core/ai/agent/tools/tool_reversibility.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/notes/notes_service.dart';
import 'package:latentspace/core/reversal/reversal_handler.dart';
import 'package:latentspace/core/reversal/reversal_service.dart';

import '../../../../helpers/test_database.dart';

/// The reversibility decision for every production tool.
///
/// Adding a production tool without adding it here fails the registry-wide
/// test below, so the classification is always an explicit, reviewed choice.
const _productionClassifications = <String, ToolReversibility>{
  'create_file': ToolReversibility.conditionallyReversible,
  'create_note': ToolReversibility.reversible,
  'delete_note': ToolReversibility.reversible,
  'edit_file': ToolReversibility.conditionallyReversible,
  'list_notes': ToolReversibility.noSideEffects,
  'organize_files': ToolReversibility.conditionallyReversible,
  'read_file': ToolReversibility.noSideEffects,
  'read_note': ToolReversibility.noSideEffects,
  'search_files': ToolReversibility.noSideEffects,
  'search_notes': ToolReversibility.noSideEffects,
  'update_note': ToolReversibility.reversible,
};

void main() {
  test('the contract has exactly the four approved classifications', () {
    expect(ToolReversibility.values, const [
      ToolReversibility.noSideEffects,
      ToolReversibility.reversible,
      ToolReversibility.conditionallyReversible,
      ToolReversibility.irreversible,
    ]);
  });

  group('production tool declarations', () {
    late AppDatabase database;
    late ToolRegistry registry;

    setUp(() {
      database = createTestDatabase();
      registry = createAgentToolRegistry(
        domainTools: createNotesTools(
          NotesService(
            database.notesDao,
            journal: database.domainActionJournalDao,
          ),
        ),
      );
    });

    tearDown(() => database.close());

    test('every production tool is classified exactly once', () {
      final registered = registry.all.map((tool) => tool.name).toSet();

      expect(registry.all, hasLength(_productionClassifications.length));
      expect(registered, _productionClassifications.keys.toSet());
    });

    test('every production tool declares its expected reversibility', () {
      for (final tool in registry.all) {
        expect(
          tool.reversibility,
          _productionClassifications[tool.name],
          reason: tool.name,
        );
      }
    });
  });

  group('ReversalResult', () {
    test('reversed carries no failure details', () {
      const result = ReversalResult.reversed();

      expect(result.outcome, ReversalOutcome.reversed);
      expect(result.reasonCode, isNull);
      expect(result.safeMessage, isNull);
    });

    test('skipped carries a safe machine-readable reason', () {
      const result = ReversalResult.skipped(
        reasonCode: 'state_changed',
        safeMessage: 'The note changed after the task, so it was kept.',
      );

      expect(result.outcome, ReversalOutcome.skipped);
      expect(result.reasonCode, 'state_changed');
      expect(result.safeMessage, contains('kept'));
    });

    test('failed carries a safe machine-readable reason', () {
      const result = ReversalResult.failed(
        reasonCode: 'restore_failed',
        safeMessage: 'The previous note content could not be restored.',
      );

      expect(result.outcome, ReversalOutcome.failed);
      expect(result.reasonCode, 'restore_failed');
      expect(result.safeMessage, contains('could not be restored'));
    });
  });

  group('ReversalSummary', () {
    test('has no kept actions when everything was reversed or nothing ran', () {
      expect(const ReversalSummary().hasKeptActions, isFalse);
      expect(const ReversalSummary(reversed: 3).hasKeptActions, isFalse);
    });

    test('reports kept actions for skipped, failed, or unresolved work', () {
      expect(const ReversalSummary(skipped: 1).hasKeptActions, isTrue);
      expect(const ReversalSummary(failed: 1).hasKeptActions, isTrue);
      expect(const ReversalSummary(unresolved: 1).hasKeptActions, isTrue);
    });
  });
}
