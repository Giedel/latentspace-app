import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/tools/tool_outcome.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/theme/app_status_colors.dart';
import 'package:latentspace/core/theme/app_theme.dart';
import 'package:latentspace/features/history/pages/task_detail_page.dart';
import 'package:latentspace/features/history/pages/task_history_page.dart';
import 'package:latentspace/shared/agent_status_display.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;

  setUp(() {
    database = createTestDatabase();
  });

  tearDown(() async {
    await database.close();
  });

  Widget buildApp(
    Widget child, {
    ThemeData? theme,
    double textScale = 1.0,
  }) {
    return ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(database)],
      child: MaterialApp(
        theme: theme ?? AppTheme.lightTheme,
        builder: (context, content) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
          ),
          child: content!,
        ),
        home: child,
      ),
    );
  }

  Future<void> disposeApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
  }

  Future<void> insertTask({
    required String id,
    required String title,
    required String status,
    String? goalOutcome,
    required DateTime createdAt,
  }) {
    return database.agentTaskDao.insertTask(
      AgentTasksCompanion.insert(
        id: id,
        title: Value(title),
        userRequest: 'request $id',
        status: Value(status),
        goalOutcome: Value(goalOutcome),
        createdAt: createdAt,
        completedAt: Value(createdAt.add(const Duration(seconds: 8))),
      ),
    );
  }

  group('historyTaskLabel and color table', () {
    const cases = <(String status, String? goal, String label)>[
      (AgentTaskStatus.cancelled, null, 'Cancelled'),
      (AgentTaskStatus.interrupted, null, 'Interrupted'),
      (AgentTaskStatus.completed, 'all_confirmed', 'Done'),
      (AgentTaskStatus.completed, 'looked_up', 'Looked up'),
      (AgentTaskStatus.failed, 'no_change', 'Failed'),
      (AgentTaskStatus.completed, 'partial', 'Partly done'),
      (AgentTaskStatus.failed, 'partial', 'Partly done'),
      (AgentTaskStatus.completed, 'not_achieved', 'Not done'),
      (AgentTaskStatus.failed, 'not_achieved', 'Not done'),
      (AgentTaskStatus.completed, 'unverified', 'Could not be confirmed'),
      (AgentTaskStatus.failed, 'unverified', 'Could not be confirmed'),
      (AgentTaskStatus.failed, 'all_confirmed', 'Could not be confirmed'),
      (AgentTaskStatus.failed, 'looked_up', 'Could not be confirmed'),
      (AgentTaskStatus.completed, 'future_value', 'Could not be confirmed'),
      (AgentTaskStatus.completed, null, 'Completed'),
      (AgentTaskStatus.failed, null, 'Failed'),
    ];

    for (final (status, goal, expected) in cases) {
      test('maps ($status, $goal) to $expected', () {
        expect(historyTaskLabel(status, goal), expected);
      });
    }

    test('assigns documented semantic colors', () {
      final colors = AppStatusColors.light;
      expect(
        historyTaskColor(colors, AgentTaskStatus.completed, 'all_confirmed'),
        colors.success,
      );
      expect(
        historyTaskColor(colors, AgentTaskStatus.completed, 'looked_up'),
        colors.neutral,
      );
      expect(
        historyTaskColor(colors, AgentTaskStatus.completed, 'partial'),
        colors.warning,
      );
      expect(
        historyTaskColor(colors, AgentTaskStatus.completed, 'not_achieved'),
        colors.danger,
      );
      expect(
        historyTaskColor(colors, AgentTaskStatus.completed, 'unverified'),
        colors.warning,
      );
      expect(
        historyTaskColor(colors, AgentTaskStatus.failed, 'all_confirmed'),
        colors.warning,
      );
      expect(
        historyTaskColor(colors, AgentTaskStatus.cancelled, null),
        colors.neutral,
      );
      expect(
        historyTaskColor(colors, AgentTaskStatus.interrupted, null),
        colors.warning,
      );
    });
  });

  testWidgets('history shows honest labels and hides completed no_change', (
    tester,
  ) async {
    final base = DateTime(2027, 1, 2, 10, 0, 0);
    await insertTask(
      id: 't-done',
      title: 'Confirmed Task',
      status: AgentTaskStatus.completed,
      goalOutcome: 'all_confirmed',
      createdAt: base,
    );
    await insertTask(
      id: 't-lookup',
      title: 'Lookup Task',
      status: AgentTaskStatus.completed,
      goalOutcome: 'looked_up',
      createdAt: base.add(const Duration(minutes: 1)),
    );
    await insertTask(
      id: 't-hidden',
      title: 'Conversation Only',
      status: AgentTaskStatus.completed,
      goalOutcome: 'no_change',
      createdAt: base.add(const Duration(minutes: 2)),
    );
    await insertTask(
      id: 't-partial',
      title: 'Partial Task',
      status: AgentTaskStatus.completed,
      goalOutcome: 'partial',
      createdAt: base.add(const Duration(minutes: 3)),
    );
    await insertTask(
      id: 't-legacy',
      title: 'Legacy Task',
      status: AgentTaskStatus.completed,
      goalOutcome: null,
      createdAt: base.add(const Duration(minutes: 4)),
    );

    await tester.pumpWidget(buildApp(const TaskHistoryPage()));
    await tester.pumpAndSettle();

    expect(find.text('Conversation Only'), findsNothing);
    expect(find.text('Done'), findsOneWidget);
    expect(find.text('Looked up'), findsOneWidget);
    expect(find.text('Partly done'), findsOneWidget);
    expect(find.text('Completed'), findsOneWidget);
    await disposeApp(tester);
  });

  testWidgets(
    'detail shows outcome chips and renders cleanly in dark mode at 2x text',
    (tester) async {
      await insertTask(
        id: 't-detail',
        title: 'Mixed Steps',
        status: AgentTaskStatus.completed,
        goalOutcome: 'partial',
        createdAt: DateTime(2027, 1, 2, 10, 0, 0),
      );
      final calls = <(String, String, ExecutionOutcome, Confirmation?)>[
        ('c1', 'create_note', ExecutionOutcome.succeeded, Confirmation.confirmed),
        ('c2', 'delete_note', ExecutionOutcome.permissionDenied, null),
        ('c3', 'update_todo', ExecutionOutcome.notRun, null),
        ('c4', 'create_event', ExecutionOutcome.invalidArguments, null),
      ];
      for (final (i, (id, tool, outcome, confirmation)) in calls.indexed) {
        await database.agentToolCallDao.insertToolCall(
          AgentToolCallsCompanion.insert(
            id: id,
            taskId: 't-detail',
            toolName: tool,
            argumentsJson: '{}',
            resultJson: Value(
              jsonEncode({
                SettledCall.auditKey: {
                  'outcome': outcome.wire,
                  if (confirmation != null) 'confirmation': confirmation.name,
                },
              }),
            ),
            riskLevel: const Value(ToolRisk.change),
            approvalState: const Value(ApprovalState.notRequired),
            startedAt: DateTime(2027, 1, 2, 10, 0, i + 1),
            completedAt: Value(DateTime(2027, 1, 2, 10, 0, i + 2)),
          ),
        );
      }

      await tester.pumpWidget(
        buildApp(
          const TaskDetailPage(taskId: 't-detail'),
          theme: AppTheme.darkTheme,
          textScale: 2.0,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Partly done'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('create_event'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Done'), findsOneWidget);
      expect(find.text('Permission denied'), findsOneWidget);
      expect(find.text('Skipped'), findsOneWidget);
      expect(find.text('Refused'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await disposeApp(tester);
    },
  );
}
