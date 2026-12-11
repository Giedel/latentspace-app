import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_response.dart';
import 'package:latentspace/core/ai/agent/agent_runner_models.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/features/agent/widgets/task_progress_timeline.dart';
import 'package:latentspace/features/agent/widgets/tool_permission_dialog.dart';
import 'package:latentspace/features/agent/widgets/understanding_review_card.dart';
import 'package:latentspace/features/home/pages/home_page.dart';
import 'package:latentspace/features/shell/controllers/assistant_overlay_controller.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_database.dart';

class _DialogHost extends StatefulWidget {
  const _DialogHost({required this.request});

  final ToolPermissionRequest request;

  @override
  State<_DialogHost> createState() => _DialogHostState();
}

class _DialogHostState extends State<_DialogHost> {
  ToolPermissionGrant? result;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          ElevatedButton(
            onPressed: () async {
              final grant = await showToolPermissionDialog(
                context,
                widget.request,
              );
              setState(() => result = grant);
            },
            child: const Text('Open'),
          ),
          if (result != null) Text('result:${result!.name}'),
        ],
      ),
    );
  }
}

ToolPermissionRequest _request(String risk) {
  return ToolPermissionRequest(
    taskId: 'task-1',
    toolCallId: 'call-1',
    toolName: 'create_file',
    risk: risk,
    arguments: const {'path': 'a.txt'},
    reason: 'This tool changes files.',
  );
}

void main() {
  testWidgets('understanding card toggles tools, validates and approves', (
    tester,
  ) async {
    final selected = <String>[];
    var approved = false;
    String? correction;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UnderstandingReviewCard(
            proposal: const UnderstandingProposal(
              understanding: 'Create a note',
              proposedActions: ['Create note.txt'],
              allowedTools: ['create_file', 'read_file'],
            ),
            selectedTools: const {'read_file'},
            onToggleTool: (name, value) => selected.add('$name:$value'),
            onApprove: () => approved = true,
            onCorrect: (text) => correction = text,
          ),
        ),
      ),
    );

    expect(find.text('Create a note'), findsOneWidget);
    expect(find.textContaining('Create note.txt'), findsOneWidget);
    expect(find.text('create_file'), findsOneWidget);

    await tester.tap(find.text('create_file'));
    expect(selected, ['create_file:true']);

    await tester.tap(find.text('Correct'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Submit correction'));
    await tester.pumpAndSettle();
    expect(find.text('Describe what should change.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Use a different name');
    await tester.tap(find.text('Submit correction'));
    await tester.pumpAndSettle();
    expect(correction, 'Use a different name');

    await tester.tap(find.text('Approve & run'));
    expect(approved, isTrue);
  });

  testWidgets('destructive permission offers allow for task', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: _DialogHost(request: _request(ToolRisk.destructive))),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('Tool permission required'), findsOneWidget);
    expect(find.text('Allow for task'), findsOneWidget);

    await tester.tap(find.text('Allow for task'));
    await tester.pumpAndSettle();
    expect(find.text('result:allowForTask'), findsOneWidget);
  });

  testWidgets('sensitive permission hides allow for task and warns', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: _DialogHost(request: _request(ToolRisk.sensitive))),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('Allow for task'), findsNothing);
    expect(
      find.textContaining('always requires a per-call decision'),
      findsOneWidget,
    );

    await tester.tap(find.text('Allow once'));
    await tester.pumpAndSettle();
    expect(find.text('result:allowOnce'), findsOneWidget);
  });

  testWidgets('deny returns deny', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: _DialogHost(request: _request(ToolRisk.destructive))),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Deny'));
    await tester.pumpAndSettle();
    expect(find.text('result:deny'), findsOneWidget);
  });

  testWidgets('timeline renders persisted events only', (tester) async {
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
        startedAt: started,
        completedAt: started.add(const Duration(seconds: 2)),
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TaskProgressTimeline(events: events)),
      ),
    );

    expect(find.text('Task execution started'), findsOneWidget);
    expect(find.text('create_file succeeded'), findsOneWidget);
  });

  testWidgets('timeline shows a waiting message when empty', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: TaskProgressTimeline(events: [])),
      ),
    );
    expect(find.text('Waiting for progress…'), findsOneWidget);
  });

  testWidgets('home opens the assistant instead of a separate agent page',
      (tester) async {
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
    await tester.tap(find.text('Assistant'));
    await tester.pumpAndSettle();

    expect(
      container.read(assistantOverlayControllerProvider),
      AssistantOverlayState.expanded,
    );
    expect(find.text('What should the agent do?'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
  });
}
