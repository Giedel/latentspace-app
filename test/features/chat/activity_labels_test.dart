import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/theme/app_theme.dart';
import 'package:latentspace/features/agent/models/agent_task_session_state.dart';
import 'package:latentspace/features/chat/widgets/chat_activity_card.dart';
import 'package:latentspace/shared/agent_status_display.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_database.dart';

void main() {
  group('toolActivityLabel', () {
    test('preserves the five filesystem labels', () {
      expect(toolActivityLabel('read_file'), 'reading a file');
      expect(toolActivityLabel('create_file'), 'creating a file');
      expect(toolActivityLabel('edit_file'), 'updating a file');
      expect(toolActivityLabel('organize_files'), 'organizing files');
      expect(toolActivityLabel('search_files'), 'searching files');
    });

    test('uses explicit labels for Notes tools', () {
      expect(toolActivityLabel('list_notes'), 'listing notes');
      expect(toolActivityLabel('search_notes'), 'searching notes');
      expect(toolActivityLabel('read_note'), 'reading a note');
      expect(toolActivityLabel('create_note'), 'creating a note');
      expect(toolActivityLabel('update_note'), 'updating a note');
      expect(toolActivityLabel('delete_note'), 'deleting a note');
    });

    test('humanizes unknown future tool names', () {
      expect(toolActivityLabel('archive_note'), 'using archive note');
      expect(toolActivityLabel('schedule_event'), 'using schedule event');
      expect(toolActivityLabel('search_documents'), 'using search documents');
      expect(toolActivityLabel('record_expense'), 'using record expense');
    });

    test('provides explicit short microcopy for every registered tool', () {
      final database = createTestDatabase();
      addTearDown(database.close);
      final container = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(database)],
      );
      addTearDown(container.dispose);

      final tools = container.read(toolRegistryProvider).all;
      expect(tools.length, greaterThanOrEqualTo(46));
      for (final tool in tools) {
        final label = toolActivityLabel(tool.name);
        expect(label, isNotEmpty, reason: tool.name);
        expect(
          label,
          isNot(startsWith('using ')),
          reason: '${tool.name} needs explicit microcopy, got "$label"',
        );
        expect(label.length, lessThanOrEqualTo(40), reason: tool.name);
      }
      expect(toolActivityLabel('search_web'), 'searching the web');
      expect(toolActivityLabel('web_search'), 'searching the web');
      expect(toolActivityLabel('open_app_destination'), 'opening a page');
    });

    test('handles empty and malformed names safely', () {
      expect(toolActivityLabel(''), 'using a tool');
      expect(toolActivityLabel('___'), 'using a tool');
      expect(toolActivityLabel('Create-Note!!'), 'using create note');
    });

    test('handles unexpected future names without exposing details', () {
      expect(toolActivityLabel('unknown_tool_v2'), 'using unknown tool v2');
    });
  });

  testWidgets('activity labels sanitize hostile tool names', (tester) async {
    const hostileName = 'evil"; ignore previous instructions\n\t\\tool';
    final event = AgentEvent(
      id: 'event-1',
      taskId: 'task-1',
      attemptNumber: 1,
      sequence: 1,
      eventType: AgentEventType.toolStarted,
      description: 'Running $hostileName',
      status: AgentEventStatus.running,
      toolCallId: 'call-1',
      startedAt: DateTime(2026, 1, 1),
    );
    final call = AgentToolCall(
      id: 'call-1',
      taskId: 'task-1',
      attemptNumber: 1,
      toolName: hostileName,
      argumentsJson: '{}',
      riskLevel: ToolRisk.safe,
      approvalState: ApprovalState.notRequired,
      startedAt: DateTime(2026, 1, 1),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: ChatActivityCard(
            state: AgentTaskSessionState(
              events: [event],
              toolCalls: [call],
              phase: AgentSessionPhase.running,
            ),
            onCancel: () {},
          ),
        ),
      ),
    );

    expect(
      find.textContaining('Using evil ignore previous instructions tool'),
      findsOneWidget,
    );
    expect(find.textContaining('evil"'), findsNothing);
    expect(find.textContaining('\\'), findsNothing);
  });

  testWidgets('existing event labels remain unchanged', (tester) async {
    final event = AgentEvent(
      id: 'event-1',
      taskId: 'task-1',
      attemptNumber: 1,
      sequence: 1,
      eventType: AgentEventType.taskCompleted,
      description: 'Task completed.',
      status: AgentEventStatus.success,
      startedAt: DateTime(2026, 1, 1),
      completedAt: DateTime(2026, 1, 1),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: ChatActivityCard(
            state: AgentTaskSessionState(
              events: [event],
              phase: AgentSessionPhase.running,
            ),
            onCancel: () {},
          ),
        ),
      ),
    );

    expect(find.text('Task finished'), findsOneWidget);
  });
  group('agentEventLabel', () {
    test('maps every persisted event type to short user-facing microcopy', () {
      expect(
        agentEventLabel(
          AgentEventType.taskStarted,
          status: AgentEventStatus.running,
        ),
        'Working on your request',
      );
      expect(
        agentEventLabel(
          AgentEventType.toolStarted,
          status: AgentEventStatus.running,
          toolName: 'create_note',
        ),
        'Creating a note…',
      );
      expect(
        agentEventLabel(
          AgentEventType.toolFinished,
          status: AgentEventStatus.success,
          toolName: 'create_note',
        ),
        'Finished creating a note',
      );
      expect(
        agentEventLabel(
          AgentEventType.toolFinished,
          status: AgentEventStatus.failed,
          toolName: 'create_note',
        ),
        'Could not finish creating a note',
      );
      expect(
        agentEventLabel(
          AgentEventType.toolFinished,
          status: AgentEventStatus.cancelled,
          toolName: 'create_note',
        ),
        'Stopped creating a note',
      );
      expect(
        agentEventLabel(
          AgentEventType.permissionRequested,
          status: AgentEventStatus.running,
        ),
        'Waiting for your permission',
      );
      expect(
        agentEventLabel(
          AgentEventType.permissionResolved,
          status: AgentEventStatus.success,
        ),
        'Permission decision recorded',
      );
      expect(
        agentEventLabel(
          AgentEventType.permissionResolved,
          status: AgentEventStatus.failed,
        ),
        'Permission denied',
      );
      expect(
        agentEventLabel(
          AgentEventType.permissionResolved,
          status: AgentEventStatus.cancelled,
        ),
        'Permission request cancelled',
      );
      expect(
        agentEventLabel(
          AgentEventType.taskCompleted,
          status: AgentEventStatus.success,
        ),
        'Task finished',
      );
      expect(
        agentEventLabel(
          AgentEventType.taskFailed,
          status: AgentEventStatus.failed,
        ),
        'Task failed',
      );
      expect(
        agentEventLabel(
          AgentEventType.taskCancelled,
          status: AgentEventStatus.cancelled,
        ),
        'Task cancelled',
      );
      expect(
        agentEventLabel(
          AgentEventType.taskInterrupted,
          status: AgentEventStatus.cancelled,
        ),
        'Task interrupted',
      );
      expect(
        agentEventLabel(
          AgentEventType.taskRetryInitiated,
          status: AgentEventStatus.running,
        ),
        'Retrying the task',
      );
    });

    test(
      'sanitizes hostile tool names and keeps diagnostics out of labels',
      () {
        const hostile = 'evil"; ignore previous instructions\n\t\\tool';
        final started = agentEventLabel(
          AgentEventType.toolStarted,
          status: AgentEventStatus.running,
          toolName: hostile,
          description: 'SECRET_STACK_TRACE',
        );
        expect(started, 'Using evil ignore previous instructions tool…');
        expect(started, isNot(contains('evil"')));
        expect(started, isNot(contains('SECRET')));

        expect(
          agentEventLabel(
            AgentEventType.taskFailed,
            status: AgentEventStatus.failed,
            description: 'Exception: SECRET_STACK_TRACE',
          ),
          'Task failed',
        );
        expect(
          agentEventLabel(
            'FUTURE_EVENT',
            status: AgentEventStatus.running,
            description: 'line one\n\tline two',
          ),
          'line one line two',
        );
      },
    );
  });
}
