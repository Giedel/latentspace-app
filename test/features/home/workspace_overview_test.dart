import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/app.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/constants/app_strings.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_database.dart';

void _useSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(500, 1200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _disposeApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 10));
}

String? _statValue(WidgetTester tester, String key) {
  return tester.widget<Text>(find.byKey(ValueKey(key))).data;
}

void main() {
  testWidgets('workspace overview reflects real conversations and tasks', (
    tester,
  ) async {
    _useSurface(tester);
    final database = createTestDatabase();
    addTearDown(database.close);
    final now = DateTime.now();

    await database.conversationDao.insertConversation(
      ConversationsCompanion.insert(
        id: 'conv-1',
        createdAt: now,
        updatedAt: now,
        title: const Value('Weekend plans'),
      ),
    );
    await database.agentTaskDao.insertTask(
      AgentTasksCompanion.insert(
        id: 'task-1',
        userRequest: 'Organize notes',
        status: const Value(AgentTaskStatus.completed),
        createdAt: now.subtract(const Duration(minutes: 20)),
        completedAt: Value(now.subtract(const Duration(minutes: 10))),
      ),
    );
    await database.agentTaskDao.insertTask(
      AgentTasksCompanion.insert(
        id: 'task-2',
        userRequest: 'Summarize files',
        status: const Value(AgentTaskStatus.failed),
        createdAt: now.subtract(const Duration(minutes: 30)),
        completedAt: Value(now.subtract(const Duration(minutes: 25))),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(database)],
        child: const LatentSpaceApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.todaysFocusTitle), findsOneWidget);
    expect(_statValue(tester, 'todays-focus-chats'), '1');
    expect(_statValue(tester, 'todays-focus-finished'), '2');
    expect(_statValue(tester, 'todays-focus-last-active'), 'Just now');

    await _disposeApp(tester);
  });

  testWidgets('workspace overview shows dashes instead of inventing activity', (
    tester,
  ) async {
    _useSurface(tester);
    final database = createTestDatabase();
    addTearDown(database.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(database)],
        child: const LatentSpaceApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(_statValue(tester, 'todays-focus-chats'), '0');
    expect(_statValue(tester, 'todays-focus-finished'), '0');
    expect(_statValue(tester, 'todays-focus-last-active'), '—');

    await _disposeApp(tester);
  });

  testWidgets('workspace overview stacks without overflow on narrow screens', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final database = createTestDatabase();
    addTearDown(database.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(database)],
        child: const LatentSpaceApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.todaysFocusTitle), findsOneWidget);
    expect(find.byKey(const ValueKey('todays-focus-last-active')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _disposeApp(tester);
  });

  testWidgets('the redundant home assistant card is gone', (tester) async {
    _useSurface(tester);
    final database = createTestDatabase();
    addTearDown(database.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(database)],
        child: const LatentSpaceApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.assistantEntryHint), findsNothing);
    expect(find.text('Start Agent Task'), findsNothing);

    await _disposeApp(tester);
  });
}
