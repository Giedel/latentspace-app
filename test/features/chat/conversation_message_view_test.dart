import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/conversations/conversation_status.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/theme/app_theme.dart';
import 'package:latentspace/features/agent/models/agent_task_session_state.dart';
import 'package:latentspace/features/chat/models/chat_state.dart';
import 'package:latentspace/features/chat/widgets/conversation_message_view.dart';
import 'package:latentspace/shared/widgets/glint_text.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = createTestDatabase());
  tearDown(() => db.close());

  final now = DateTime(2026, 12, 28, 21);

  ConversationMessage message(String content, {bool generating = false}) =>
      ConversationMessage(
        id: 'reply',
        conversationId: 'chat',
        role: ConversationRole.assistant,
        content: content,
        status: generating
            ? ConversationMessageStatus.generating
            : ConversationMessageStatus.completed,
        sequence: 2,
        createdAt: now,
      );

  Future<void> saveTask({
    String status = AgentTaskStatus.completed,
    String approval = ApprovalState.notRequired,
    String tool = 'list_upcoming',
    String risk = ToolRisk.safe,
    String result = '{"count":2}',
    String step = AgentEventStatus.success,
  }) async {
    await db.agentTaskDao.insertTask(
      AgentTasksCompanion.insert(
        id: 'task',
        userRequest: 'What events do I have?',
        status: Value(status),
        assistantMessageId: const Value('reply'),
        createdAt: now,
        completedAt: Value(now.add(const Duration(seconds: 93))),
      ),
    );
    await db.agentToolCallDao.insertToolCall(
      AgentToolCallsCompanion.insert(
        id: 'call',
        taskId: 'task',
        toolName: tool,
        argumentsJson: '{}',
        resultJson: Value(result),
        riskLevel: Value(risk),
        approvalState: Value(approval),
        startedAt: now,
      ),
    );
    for (final (index, type, toolCall, metadata, seconds) in [
      (
        1,
        AgentEventType.taskStarted,
        null,
        '{"introduction":"Let me look."}',
        0,
      ),
      (
        5,
        AgentEventType.toolStarted,
        'call',
        '{"activity":"Looking at your week"}',
        0,
      ),
      // Half a minute of waiting for the user does not count as work.
      (2, AgentEventType.permissionRequested, 'call', null, 10),
      (3, AgentEventType.permissionResolved, 'call', null, 40),
      (4, AgentEventType.toolFinished, 'call', null, 41),
    ]) {
      await db.agentEventDao.insertEvent(
        AgentEventsCompanion.insert(
          id: 'event-$index',
          taskId: 'task',
          sequence: index,
          eventType: type,
          description: '',
          status: Value(
            type == AgentEventType.toolFinished
                ? step
                : AgentEventStatus.success,
          ),
          toolCallId: Value(toolCall),
          metadataJson: Value(metadata),
          startedAt: now.add(Duration(seconds: seconds)),
        ),
      );
    }
  }

  Future<void> show(
    WidgetTester tester,
    ConversationMessage message, [
    ChatState state = const ChatState(),
  ]) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: ConversationMessageView(message: message, state: state),
          ),
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  /// Lets the database streams close before the test ends.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 20));
  }

  testWidgets('a reopened chat still shows the steps between both texts', (
    tester,
  ) async {
    await tester.runAsync(saveTask);
    await show(tester, message('Let me look.\n\nYou have no events.'));

    final line = find.text('Worked for 1m 3s');
    expect(line, findsOneWidget);
    double top(Finder finder) => tester.getTopLeft(finder).dy;
    expect(top(find.text('Let me look.')), lessThan(top(line)));
    final outcome = find.text('You have no events.');
    expect(top(line), lessThan(top(outcome)));
    double bottom(Finder finder) => tester.getBottomLeft(finder).dy;
    final gapBefore = top(line) - bottom(find.text('Let me look.'));
    expect(gapBefore, lessThan(top(outcome) - bottom(line)));

    expect(find.text('Looking at your week'), findsNothing);
    await tester.tap(line);
    await tester.pump();
    // One row for the step: its name, and what really came out of it.
    expect(find.text('Looking at your week'), findsOneWidget);
    expect(find.text('2 found'), findsOneWidget);
    expect(find.textContaining('Finished'), findsNothing);
    await close(tester);
  });

  testWidgets('an action the user did not allow is skipped, not failed', (
    tester,
  ) async {
    await tester.runAsync(() => saveTask(approval: ApprovalState.denied));
    await show(tester, message("Let me look.\n\nOkay, I won't do that."));
    await tester.tap(find.text('Skipped'));
    await tester.pump();
    expect(find.text('You did not allow this'), findsOneWidget);
    expect(find.textContaining('ailed'), findsNothing);
    await close(tester);
  });

  for (final (tool, result, step, detail) in [
    (
      'create_event',
      '{"title":"Dentist","start_at":"${DateTime(2027, 1, 1, 16).toUtc().toIso8601String()}","created":true}',
      AgentEventStatus.success,
      'Added Dentist, Fri 1 Jan, 16:00',
    ),
    (
      'delete_transaction',
      '{"kind":"expense","amount_minor":25000,"currency":"PHP","occurred_on":"2026-12-28","deleted":true}',
      AgentEventStatus.success,
      'Deleted ₱250.00, 2026-12-28',
    ),
    (
      'create_event',
      '{"status":"error","error_code":"invalid_arguments"}',
      AgentEventStatus.failed,
      'Did not work: the details were wrong',
    ),
    (
      'create_event',
      '{"status":"error","error_code":"outcome_unknown"}',
      AgentEventStatus.failed,
      'Reported an error. It may have been saved',
    ),
    (
      'update_note',
      '{"status":"error","error_code":"unclear_target"}',
      AgentEventStatus.failed,
      'Not done: it was not clear which one',
    ),
    (
      'create_event',
      '{"status":"error","error_code":"unknown_tool"}',
      AgentEventStatus.failed,
      'Did not work: this is not available',
    ),
  ]) {
    testWidgets('a step shows its result, not a claim: $detail', (
      tester,
    ) async {
      await tester.runAsync(
        () => saveTask(
          tool: tool,
          risk: ToolRisk.change,
          result: result,
          step: step,
        ),
      );
      await show(tester, message('Let me look.\n\nI have done it.'));
      await tester.tap(find.text('Worked for 1m 3s'));
      await tester.pump();
      expect(find.text('Looking at your week'), findsOneWidget);
      expect(find.text(detail), findsOneWidget);
      await close(tester);
    });
  }

  testWidgets('a running request shows the current step in its own words', (
    tester,
  ) async {
    await show(
      tester,
      message('', generating: true),
      const ChatState(
        streamingMessageId: 'reply',
        streamingContent: '',
        agent: AgentTaskSessionState(
          phase: AgentSessionPhase.running,
          messageId: 'reply',
          activity: 'Looking at your week.',
        ),
      ),
    );
    expect(
      find.widgetWithText(GlintText, 'Looking at your week…'),
      findsOneWidget,
    );
    expect(find.text('Working…'), findsNothing);
    await close(tester);
  });

  testWidgets('a running request glints between the texts', (tester) async {
    await show(
      tester,
      message('', generating: true),
      const ChatState(
        streamingMessageId: 'reply',
        streamingContent: 'Let me look.',
        agent: AgentTaskSessionState(
          phase: AgentSessionPhase.running,
          messageId: 'reply',
          introduction: 'Let me look.',
        ),
      ),
    );
    expect(find.text('Let me look.'), findsOneWidget);
    expect(find.widgetWithText(GlintText, 'Working…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.textContaining('Generating'), findsNothing);
    await close(tester);
  });

  testWidgets('waiting for the first words shows one Thinking line', (
    tester,
  ) async {
    await show(
      tester,
      message('', generating: true),
      const ChatState(isGenerating: true, streamingMessageId: 'reply'),
    );
    expect(find.widgetWithText(GlintText, 'Thinking…'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a plain answer has no activity line', (tester) async {
    await show(tester, message('Because of scattering.'));
    expect(find.text('Because of scattering.'), findsOneWidget);
    expect(find.textContaining('Done'), findsNothing);
    await close(tester);
  });

  testWidgets('reduced motion shows still text', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: GlintText('Working…'),
        ),
      ),
    );
    expect(find.byType(ShaderMask), findsNothing);
    await tester.pumpAndSettle();
  });
}
