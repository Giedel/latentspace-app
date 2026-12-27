import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_response.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/features/agent/widgets/task_progress_timeline.dart';
import 'package:latentspace/features/agent/widgets/understanding_review_card.dart';
import 'package:latentspace/core/constants/app_strings.dart';
import 'package:latentspace/features/home/pages/home_page.dart';
import 'package:latentspace/features/shell/controllers/assistant_overlay_controller.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_database.dart';

void main() {
  testWidgets('understanding card approves or submits a correction', (
    tester,
  ) async {
    var approved = false;
    String? correction;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UnderstandingReviewCard(
            proposal: const UnderstandingProposal(
              understanding: 'Create a note',
              proposedActions: ['Create note.txt'],
            ),
            onApprove: () => approved = true,
            onCorrect: (text) => correction = text,
          ),
        ),
      ),
    );

    expect(find.text('Create a note'), findsOneWidget);
    expect(find.textContaining('Create note.txt'), findsOneWidget);
    // Tools are no longer user-selectable; execution is gated by permission
    // mode instead.
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(find.byType(Checkbox), findsNothing);
    expect(find.byType(Switch), findsNothing);
    expect(
      find.textContaining('does not grant tool permissions'),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField), 'Use a different name');
    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();
    expect(correction, 'Use a different name');
    expect(approved, isFalse);

    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();
    expect(approved, isTrue);
  });

  testWidgets('timeline renders persisted events with shared microcopy', (
    tester,
  ) async {
    final started = DateTime(2026, 1, 1, 10, 0, 0);
    final events = [
      AgentEvent(
        id: 'e1',
        taskId: 'task-1',
        attemptNumber: 1,
        sequence: 1,
        eventType: AgentEventType.taskStarted,
        description: 'Task execution started',
        status: AgentEventStatus.running,
        startedAt: started,
      ),
      AgentEvent(
        id: 'e2',
        taskId: 'task-1',
        attemptNumber: 1,
        sequence: 2,
        eventType: AgentEventType.toolFinished,
        description: 'create_file succeeded',
        status: AgentEventStatus.success,
        toolCallId: 'call-1',
        startedAt: started,
        completedAt: started.add(const Duration(seconds: 2)),
      ),
    ];
    final toolCalls = [
      AgentToolCall(
        id: 'call-1',
        taskId: 'task-1',
        attemptNumber: 1,
        toolName: 'create_file',
        argumentsJson: '{}',
        riskLevel: ToolRisk.safe,
        approvalState: ApprovalState.notRequired,
        startedAt: started,
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TaskProgressTimeline(events: events, toolCalls: toolCalls),
        ),
      ),
    );

    expect(find.text('Working on your request'), findsOneWidget);
    expect(find.text('Finished creating a file'), findsOneWidget);
    expect(find.text('Task execution started'), findsNothing);
    expect(find.text('create_file succeeded'), findsNothing);
  });

  testWidgets('timeline shows a waiting message when empty', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: TaskProgressTimeline(events: [])),
      ),
    );
    expect(find.text('Waiting for progress…'), findsOneWidget);
  });

  testWidgets('home opens the assistant instead of a separate agent page', (
    tester,
  ) async {
    final database = createTestDatabase();
    addTearDown(database.close);
    final container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(database)],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: HomePage())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Start Agent Task'), findsNothing);
    expect(find.text(AppStrings.assistantEntryHint), findsNothing);

    final chatEntry = find.text(AppStrings.recentChatsEmptyTitle);
    await tester.ensureVisible(chatEntry);
    await tester.pumpAndSettle();
    await tester.tap(chatEntry);
    await tester.pumpAndSettle();

    expect(
      container.read(assistantOverlayControllerProvider),
      AssistantOverlayState.open,
    );
    expect(find.text('What should the agent do?'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
  });
}
