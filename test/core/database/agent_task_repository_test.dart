import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/workspace_repository.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late WorkspaceRepository workspaceRepository;
  late AgentTaskRepository repository;
  late String workspaceId;

  setUp(() async {
    database = createTestDatabase();
    workspaceRepository = WorkspaceRepository(database.workspaceDao);
    repository = AgentTaskRepository(database.agentTaskDao);
    final workspace = await workspaceRepository.add(
      name: 'Notes',
      rootUri: 'content://tree/notes',
    );
    workspaceId = workspace.id;
  });

  tearDown(() async {
    await database.close();
  });

  group('AgentTaskRepository', () {
    test('creates a queued task with a workspace snapshot', () async {
      final task = await repository.create(
        userRequest: '  Summarize my notes  ',
        workspaceId: workspaceId,
        workspaceLabel: 'Notes',
        title: 'Summary',
      );

      expect(task.userRequest, 'Summarize my notes');
      expect(task.status, AgentTaskStatus.queued);
      expect(task.attemptCount, 1);
      expect(task.validationStatus, AgentValidationStatus.notRequired);
      expect(task.workspaceId, workspaceId);
      expect(task.workspaceLabel, 'Notes');
      expect(task.title, 'Summary');
    });

    test('persists message links with the task insert', () async {
      final linked = await repository.create(
        userRequest: 'Linked task',
        workspaceId: workspaceId,
        userMessageId: 'user-message-1',
        assistantMessageId: 'assistant-message-1',
      );

      expect(linked.userMessageId, 'user-message-1');
      expect(linked.assistantMessageId, 'assistant-message-1');

      final unlinked = await repository.create(
        userRequest: 'Unlinked task',
        workspaceId: workspaceId,
      );
      expect(unlinked.userMessageId, isNull);
      expect(unlinked.assistantMessageId, isNull);
    });

    test('rejects an empty request', () async {
      await expectLater(
        repository.create(userRequest: '   ', workspaceId: workspaceId),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('walks through the task lifecycle', () async {
      final task = await repository.create(
        userRequest: 'Do work',
        workspaceId: workspaceId,
      );

      expect(await repository.markRunning(task.id), isTrue);
      expect(
        (await repository.findById(task.id))?.status,
        AgentTaskStatus.running,
      );

      expect(
        await repository.markCompleted(
          task.id,
          goalOutcome: GoalOutcome.allConfirmed,
          resultPayload: '{"ok":true}',
        ),
        isTrue,
      );
      final completed = await repository.findById(task.id);
      expect(completed?.status, AgentTaskStatus.completed);
      expect(completed?.resultPayload, '{"ok":true}');
      expect(completed?.completedAt, isNotNull);

      expect(
        await repository.setValidationStatus(
          task.id,
          AgentValidationStatus.pending,
        ),
        isTrue,
      );
      expect(
        (await repository.findById(task.id))?.validationStatus,
        AgentValidationStatus.pending,
      );
    });

    test('marks failures, cancellations, and attempts', () async {
      final task = await repository.create(
        userRequest: 'Do work',
        workspaceId: workspaceId,
      );

      expect(
        await repository.markFailed(
          task.id,
          goalOutcome: GoalOutcome.notAchieved,
          errorDetails: 'boom',
        ),
        isTrue,
      );
      expect(
        (await repository.findById(task.id))?.status,
        AgentTaskStatus.failed,
      );

      final other = await repository.create(
        userRequest: 'Do other work',
        workspaceId: workspaceId,
      );
      expect(await repository.markCancelled(other.id), isTrue);
      expect(
        (await repository.findById(other.id))?.status,
        AgentTaskStatus.cancelled,
      );

      expect(await repository.incrementAttempt(task.id), 1);
      expect((await repository.findById(task.id))?.attemptCount, 2);
    });

    test('a completed task cannot be marked cancelled', () async {
      final task = await repository.create(
        userRequest: 'Do work',
        workspaceId: workspaceId,
      );
      await repository.markRunning(task.id);
      expect(
        await repository.markCompleted(
          task.id,
          goalOutcome: GoalOutcome.allConfirmed,
        ),
        isTrue,
      );

      expect(await repository.markCancelled(task.id), isFalse);

      final persisted = await repository.findById(task.id);
      expect(persisted!.status, AgentTaskStatus.completed);
    });

    test('enters a state only from one that allows it', () async {
      const allowed = {
        AgentTaskStatus.queued: {
          'running',
          'failed',
          'cancelled',
          'interrupted',
        },
        AgentTaskStatus.running: {
          'waiting_permission',
          'completed',
          'failed',
          'cancelled',
          'interrupted',
        },
        AgentTaskStatus.waitingPermission: {
          'running',
          'failed',
          'cancelled',
          'interrupted',
        },
        AgentTaskStatus.completed: <String>{},
        AgentTaskStatus.failed: <String>{},
        AgentTaskStatus.cancelled: <String>{},
        AgentTaskStatus.interrupted: <String>{},
      };
      final enter = <String, Future<bool> Function(String id)>{
        AgentTaskStatus.running: repository.markRunning,
        AgentTaskStatus.waitingPermission: repository.markWaitingPermission,
        AgentTaskStatus.completed: (id) =>
            repository.markCompleted(id, goalOutcome: GoalOutcome.partial),
        AgentTaskStatus.failed: (id) => repository.markFailed(
          id,
          goalOutcome: GoalOutcome.notAchieved,
          errorDetails: 'late',
        ),
        AgentTaskStatus.cancelled: repository.markCancelled,
        AgentTaskStatus.interrupted: (id) =>
            repository.markInterrupted(id, errorDetails: 'late'),
      };
      expect(allowed.keys, unorderedEquals(AgentTaskStatus.all));
      for (final MapEntry(key: from, value: targets) in allowed.entries) {
        for (final MapEntry(key: to, value: change) in enter.entries) {
          final task = await repository.create(userRequest: 'Do work');
          await database.agentTaskDao.updateStatus(task.id, from);
          final isAllowed = targets.contains(to);
          expect(await change(task.id), isAllowed, reason: '$from to $to');
          expect(
            (await repository.findById(task.id))!.status,
            isAllowed ? to : from,
            reason: '$from to $to',
          );
        }
      }
    });

    test('finds only active tasks', () async {
      final first = await repository.create(
        userRequest: 'First',
        workspaceId: workspaceId,
      );
      await repository.markRunning(first.id);

      final active = await repository.findActiveTask();
      expect(active?.id, first.id);

      await repository.markCompleted(
        first.id,
        goalOutcome: GoalOutcome.allConfirmed,
      );
      expect(await repository.findActiveTask(), isNull);
    });

    test('deletes a task', () async {
      final task = await repository.create(
        userRequest: 'Do work',
        workspaceId: workspaceId,
      );
      expect(await repository.delete(task.id), 1);
      expect(await repository.findById(task.id), isNull);
    });

    test(
      'finds other tasks referencing a message in either link column',
      () async {
        final userOwner = await repository.create(
          userRequest: 'user owner',
          userMessageId: 'shared-message',
        );
        final assistantOwner = await repository.create(
          userRequest: 'assistant owner',
          assistantMessageId: 'shared-message',
        );
        final unrelated = await repository.create(
          userRequest: 'unrelated',
          userMessageId: 'other-message',
        );

        final references = await database.agentTaskDao
            .findTasksReferencingMessage(
              'shared-message',
              excludingTaskId: userOwner.id,
            );

        expect(references.map((task) => task.id), contains(assistantOwner.id));
        expect(
          references.map((task) => task.id),
          isNot(contains(userOwner.id)),
        );
        expect(
          references.map((task) => task.id),
          isNot(contains(unrelated.id)),
        );
      },
    );
  });
}
