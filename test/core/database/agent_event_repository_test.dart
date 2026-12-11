import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/repositories/agent_event_repository.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/workspace_repository.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late AgentTaskRepository taskRepository;
  late AgentEventRepository repository;
  late String taskId;

  setUp(() async {
    database = createTestDatabase();
    taskRepository = AgentTaskRepository(database.agentTaskDao);
    repository = AgentEventRepository(database.agentEventDao);
    final workspace = await WorkspaceRepository(database.workspaceDao)
        .add(name: 'Notes', rootUri: 'content://tree/notes');
    final task = await taskRepository.create(
      userRequest: 'Do work',
      workspaceId: workspace.id,
    );
    taskId = task.id;
  });

  tearDown(() async {
    await database.close();
  });

  group('AgentEventRepository', () {
    test('assigns increasing sequence numbers within an attempt', () async {
      await repository.append(
        taskId: taskId,
        attemptNumber: 1,
        eventType: AgentEventType.taskStarted,
        description: 'Started',
      );
      await repository.append(
        taskId: taskId,
        attemptNumber: 1,
        eventType: AgentEventType.toolStarted,
        description: 'Reading file',
        status: AgentEventStatus.success,
      );

      final events = await repository.getForTask(taskId);
      expect(events.map((e) => e.sequence), [1, 2]);
      expect(events.first.eventType, AgentEventType.taskStarted);
      expect(events.last.description, 'Reading file');
    });

    test('restarts sequence numbers for a new attempt', () async {
      await repository.append(
        taskId: taskId,
        attemptNumber: 1,
        eventType: AgentEventType.taskStarted,
        description: 'Attempt one',
      );
      await repository.append(
        taskId: taskId,
        attemptNumber: 2,
        eventType: AgentEventType.taskRetryInitiated,
        description: 'Retry',
      );

      final secondAttempt = await repository.getForTask(
        taskId,
        attemptNumber: 2,
      );
      expect(secondAttempt, hasLength(1));
      expect(secondAttempt.single.sequence, 1);
      expect(secondAttempt.single.attemptNumber, 2);
    });

    test('persists optional metadata and tool call links', () async {
      final id = await repository.append(
        taskId: taskId,
        attemptNumber: 1,
        eventType: AgentEventType.toolFinished,
        description: 'Wrote file',
        toolCallId: 'call-1',
        metadataJson: '{"path":"notes.txt"}',
        completedAt: DateTime.now(),
      );

      final events = await repository.getForTask(taskId);
      final event = events.singleWhere((e) => e.id == id);
      expect(event.toolCallId, 'call-1');
      expect(event.metadataJson, contains('notes.txt'));
      expect(event.completedAt, isNotNull);
    });

    test(
      'appendIfAbsent inserts once and skips repeated calls with same type',
      () async {
        await repository.append(
          taskId: taskId,
          attemptNumber: 1,
          eventType: AgentEventType.taskStarted,
          description: 'Started',
        );

        final firstId = await repository.appendIfAbsent(
          taskId: taskId,
          attemptNumber: 1,
          eventType: AgentEventType.taskCompleted,
          description: 'Completed',
          status: AgentEventStatus.success,
        );
        final duplicateId = await repository.appendIfAbsent(
          taskId: taskId,
          attemptNumber: 1,
          eventType: AgentEventType.taskCompleted,
          description: 'Completed again',
          status: AgentEventStatus.success,
        );

        expect(firstId, isNotNull);
        expect(duplicateId, isNull);

        final events = await repository.getForTask(taskId, attemptNumber: 1);
        expect(events.map((e) => e.eventType), [
          AgentEventType.taskStarted,
          AgentEventType.taskCompleted,
        ]);
        expect(events.map((e) => e.sequence), [1, 2]);
      },
    );

    test('appendIfAbsent prevents duplicates under concurrent calls', () async {
      await repository.append(
        taskId: taskId,
        attemptNumber: 1,
        eventType: AgentEventType.taskStarted,
        description: 'Started',
      );

      final results = await Future.wait(
        List.generate(
          5,
          (_) => repository.appendIfAbsent(
            taskId: taskId,
            attemptNumber: 1,
            eventType: AgentEventType.taskCancelled,
            description: 'Cancelled',
            status: AgentEventStatus.cancelled,
          ),
        ),
      );

      expect(results.whereType<String>(), hasLength(1));

      final events = await repository.getForTask(taskId, attemptNumber: 1);
      expect(events.map((e) => e.eventType), [
        AgentEventType.taskStarted,
        AgentEventType.taskCancelled,
      ]);
      expect(events.map((e) => e.sequence), [1, 2]);

      final attempt2Id = await repository.appendIfAbsent(
        taskId: taskId,
        attemptNumber: 2,
        eventType: AgentEventType.taskCancelled,
        description: 'Attempt 2 cancelled',
        status: AgentEventStatus.cancelled,
      );
      expect(attempt2Id, isNotNull);
      final attempt2Events = await repository.getForTask(
        taskId,
        attemptNumber: 2,
      );
      expect(attempt2Events.single.sequence, 1);
    });
  });
}
