import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';
import 'package:latentspace/core/memory/memory_models.dart';
import 'package:latentspace/core/memory/memory_service.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/memory/pages/memory_page.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late MemoryService memory;

  setUp(() {
    db = createTestDatabase();
    memory = MemoryService(
      items: db.memoryItemDao,
      tags: db.memoryTagDao,
      links: db.memoryLinkDao,
      events: db.memoryEventDao,
      settings: SettingsRepository(db.settingsDao),
      clock: () => DateTime.utc(2026, 12, 24, 12),
    );
  });

  tearDown(() async {
    await db.close();
  });

  Widget buildApp() {
    return ProviderScope(
      overrides: [memoryServiceProvider.overrideWithValue(memory)],
      child: const MaterialApp(home: MemoryPage()),
    );
  }

  Future<MemoryItem> seed({
    required String value,
    MemoryKind kind = MemoryKind.preference,
    MemorySensitivity sensitivity = MemorySensitivity.normal,
    String sourceLabel = 'User note',
  }) async {
    final result = await memory.contribute(
      MemoryContribution(
        value: value,
        kind: kind,
        sensitivity: sensitivity,
        source: MemorySource(
          type: MemorySourceType.user,
          label: sourceLabel,
        ),
      ),
    );
    return result.item;
  }

  testWidgets('shows empty state when no memories exist', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(find.text('No memories yet'), findsOneWidget);
  });

  testWidgets('displays memories, supports search and category filter', (
    tester,
  ) async {
    await seed(
      value: 'Prefers concise summaries',
      kind: MemoryKind.preference,
      sourceLabel: 'Chat setting',
    );
    await seed(
      value: 'Morning review at 09:00',
      kind: MemoryKind.routine,
      sensitivity: MemorySensitivity.sensitive,
      sourceLabel: 'Planner',
    );

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(find.text('Prefers concise summaries'), findsOneWidget);
    expect(find.text('Morning review at 09:00'), findsOneWidget);
    expect(find.text('Sensitive'), findsOneWidget);
    expect(find.textContaining('Chat setting'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('memory-search')),
      'concise',
    );
    await tester.pumpAndSettle();

    expect(find.text('Prefers concise summaries'), findsOneWidget);
    expect(find.text('Morning review at 09:00'), findsNothing);
  });

  testWidgets('edits and soft-deletes a memory from the detail sheet', (
    tester,
  ) async {
    final item = await seed(value: 'Prefers light mode');

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Prefers light mode'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('memory-edit-field')),
      'Prefers dark mode',
    );
    await tester.tap(find.byKey(const ValueKey('memory-save-button')));
    await tester.pumpAndSettle();

    expect(find.text('Prefers dark mode'), findsOneWidget);
    expect((await memory.getById(item.id))!.item.revision, 2);

    await tester.tap(find.text('Prefers dark mode'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('memory-delete-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('memory-delete-confirm')));
    await tester.pumpAndSettle();

    expect(find.text('No memories yet'), findsOneWidget);
    expect(await memory.getById(item.id), isNull);
    expect(await memory.getById(item.id, includeDeleted: true), isNotNull);
  });

  testWidgets('category chip filter narrows results and clears cleanly', (
    tester,
  ) async {
    await seed(value: 'Prefers dark mode', kind: MemoryKind.preference);
    await seed(value: 'Team standup at 10:00', kind: MemoryKind.routine);

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilterChip, 'Routine'));
    await tester.pumpAndSettle();

    expect(find.text('Team standup at 10:00'), findsOneWidget);
    expect(find.text('Prefers dark mode'), findsNothing);

    await tester.tap(find.widgetWithText(FilterChip, 'All'));
    await tester.pumpAndSettle();

    expect(find.text('Prefers dark mode'), findsOneWidget);
    expect(find.text('Team standup at 10:00'), findsOneWidget);
  });

  testWidgets('shows safe validation error when saving an empty value', (
    tester,
  ) async {
    await seed(value: 'Keep this value');

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Keep this value'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('memory-edit-field')),
      '   ',
    );
    await tester.tap(find.byKey(const ValueKey('memory-save-button')));
    await tester.pumpAndSettle();

    expect(find.text('Memory value must not be empty'), findsOneWidget);
    expect(find.byKey(const ValueKey('memory-edit-field')), findsOneWidget);
  });
}
