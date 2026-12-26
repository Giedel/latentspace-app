import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/repositories/agent_event_repository.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/workspace_repository.dart';
import 'package:latentspace/core/services/recovery_service.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late AgentTaskRepository taskRepository;
  late AgentEventRepository eventRepository;
  late RecoveryService recoveryService;
  late String workspaceId;

  setUp(() async {
    database = createTestDatabase();
    taskRepository = AgentTaskRepository(database.agentTaskDao);
    eventRepository = AgentEventRepository(database.agentEventDao);
    recoveryService = RecoveryService(database);
    final workspace = await WorkspaceRepository(database.workspaceDao)
        .add(name: 'Notes', rootUri: 'content://tree/notes');
    workspaceId = workspace.id;
  });

  tearDown(() async {
    await database.close();
  });

  group('RecoveryService', () {
    test('marks active tasks as interrupted and logs an event', () async {
      final running = await taskRepository.create(
        userRequest: 'Running task',
        workspaceId: workspaceId,
      );
      await taskRepository.markRunning(running.id);

      final queued = await taskRepository.create(
        userRequest: 'Queued task',
        workspaceId: workspaceId,
      );

      final result = await recoveryService.recoverInterruptedTasks();

      expect(result.recoveredCount, 2);
      expect(result.recoveredTaskIds, containsAll([running.id, queued.id]));

      for (final id in [running.id, queued.id]) {
        final task = await taskRepository.findById(id);
        expect(task?.status, AgentTaskStatus.interrupted);
        expect(task?.errorDetails, contains('interrupted'));

        final events = await eventRepository.getForTask(id);
        expect(events, hasLength(1));
        expect(events.single.eventType, AgentEventType.taskInterrupted);
        expect(events.single.status, AgentEventStatus.failed);
      }
    });

    test('is idempotent once tasks are interrupted', () async {
      final task = await taskRepository.create(
        userRequest: 'Running task',
        workspaceId: workspaceId,
      );
      await taskRepository.markRunning(task.id);

      final first = await recoveryService.recoverInterruptedTasks();
      expect(first.recoveredCount, 1);

      final second = await recoveryService.recoverInterruptedTasks();
      expect(second.recoveredCount, 0);
      expect(await eventRepository.getForTask(task.id), hasLength(1));
    });

    test('reconciles unfinished tool calls as interrupted', () async {
      final task = await taskRepository.create(userRequest: 'Crashed tool');
      await taskRepository.markRunning(task.id);
      await database.agentToolCallDao.insertToolCall(
        AgentToolCallsCompanion.insert(
          id: 'call-1',
          taskId: task.id,
          toolName: 'create_note',
          argumentsJson: '{}',
          startedAt: DateTime.utc(2026, 12, 26),
        ),
      );

      await recoveryService.recoverInterruptedTasks();

      final calls = await database.agentToolCallDao.getForTask(task.id);
      expect(calls.single.completedAt, isNotNull);
      expect(calls.single.errorDetails, contains('interrupted'));
    });

    test('does not touch completed tasks', () async {
      final task = await taskRepository.create(
        userRequest: 'Done task',
        workspaceId: workspaceId,
      );
      await taskRepository.markCompleted(task.id, resultPayload: 'done');

      final result = await recoveryService.recoverInterruptedTasks();
      expect(result.recoveredCount, 0);
      expect(
        (await taskRepository.findById(task.id))?.status,
        AgentTaskStatus.completed,
      );
    });

    test('does not touch cancelled tasks', () async {
      final task = await taskRepository.create(
        userRequest: 'Cancelled task',
        workspaceId: workspaceId,
      );
      await taskRepository.markCancelled(task.id);

      final result = await recoveryService.recoverInterruptedTasks();
      expect(result.recoveredCount, 0);
      expect(
        (await taskRepository.findById(task.id))?.status,
        AgentTaskStatus.cancelled,
      );
      final events = await eventRepository.getForTask(task.id);
      expect(
        events.where((e) => e.eventType == AgentEventType.taskInterrupted),
        isEmpty,
      );
    });

    test('recovered tasks no longer block starting a new task', () async {
      final stale = await taskRepository.create(
        userRequest: 'Stale task',
        workspaceId: workspaceId,
      );
      await taskRepository.markRunning(stale.id);
      expect(await taskRepository.findActiveTask(), isNotNull);

      await recoveryService.recoverInterruptedTasks();

      expect(await taskRepository.findActiveTask(), isNull);
      final next = await taskRepository.create(
        userRequest: 'Next task',
        workspaceId: workspaceId,
      );
      expect((await taskRepository.findActiveTask())?.id, next.id);
    });

    test(
      'does not overwrite a task completed after active tasks were queried',
      () async {
        final task = await taskRepository.create(
          userRequest: 'Completing during recovery',
          workspaceId: workspaceId,
        );
        await taskRepository.markRunning(task.id);

        final result = await recoveryService.recoverInterruptedTasks(
          beforeRecoverTask: (taskId) async {
            await taskRepository.markCompleted(
              taskId,
              resultPayload: 'completed in time',
              onlyIfActive: true,
            );
          },
        );

        expect(result.recoveredCount, 0);
        expect(result.recoveredTaskIds, isEmpty);

        final persisted = await taskRepository.findById(task.id);
        expect(persisted?.status, AgentTaskStatus.completed);
        expect(persisted?.resultPayload, 'completed in time');

        final events = await eventRepository.getForTask(task.id);
        expect(
          events.where((e) => e.eventType == AgentEventType.taskInterrupted),
          isEmpty,
        );
      },
    );
  });
}
