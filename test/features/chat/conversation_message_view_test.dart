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
        toolName: 'list_upcoming',
        argumentsJson: '{}',
        riskLevel: const Value(ToolRisk.safe),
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
          status: const Value(AgentEventStatus.success),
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

    expect(find.text('Finished checking upcoming items'), findsNothing);
    await tester.tap(line);
    await tester.pump();
    expect(find.text('Finished checking upcoming items'), findsOneWidget);
    await close(tester);
  });

  testWidgets('an action the user did not allow is skipped, not failed', (
    tester,
  ) async {
    await tester.runAsync(() => saveTask(approval: ApprovalState.denied));
    await show(tester, message("Let me look.\n\nOkay, I won't do that."));
    await tester.tap(find.text('Skipped'));
    await tester.pump();
    expect(find.text('Stopped checking upcoming items'), findsOneWidget);
    expect(find.textContaining('ailed'), findsNothing);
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
