import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late ProviderContainer container;

  setUp(() {
    database = createTestDatabase();
    container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(database)],
    );
  });

  tearDown(() async {
    container.dispose();
    await database.close();
  });

  group('database providers', () {
    test('share the overridden database instance', () {
      expect(container.read(appDatabaseProvider), same(database));
      expect(container.read(workspaceDaoProvider), same(database.workspaceDao));
      expect(container.read(agentTaskDaoProvider), same(database.agentTaskDao));
      expect(
        container.read(reversalFailureReportDaoProvider),
        same(database.reversalFailureReportDao),
      );
    });

    test('repositories persist through the overridden database', () async {
      final workspaces = container.read(workspaceRepositoryProvider);
      final tasks = container.read(agentTaskRepositoryProvider);

      final workspace = await workspaces.add(
        name: 'Notes',
        rootUri: 'content://tree/notes',
      );
      final task = await tasks.create(
        userRequest: 'Summarize',
        workspaceId: workspace.id,
      );

      final stored = await container
          .read(agentTaskRepositoryProvider)
          .findById(task.id);
      expect(stored?.id, task.id);
      expect((await workspaces.getAll()), hasLength(1));
    });

    test('settings repository round-trips values', () async {
      final settings = container.read(settingsRepositoryProvider);
      await settings.setString('engine', 'litert');
      expect(await settings.getString('engine'), 'litert');
    });
  });

  group('foreign-key cascades', () {
    test(
      'deleting a task removes events, tool calls, artifacts, snapshots',
      () async {
        final workspaces = container.read(workspaceRepositoryProvider);
        final tasks = container.read(agentTaskRepositoryProvider);
        final events = container.read(agentEventRepositoryProvider);

        final workspace = await workspaces.add(
          name: 'Notes',
          rootUri: 'content://tree/notes',
        );
        final task = await tasks.create(
          userRequest: 'Do work',
          workspaceId: workspace.id,
        );
        await events.append(
          taskId: task.id,
          attemptNumber: 1,
          eventType: 'TASK_STARTED',
          description: 'Started',
        );
        final callId = 'call-1';
        await database
            .into(database.agentToolCalls)
            .insert(
              AgentToolCallsCompanion.insert(
                id: callId,
                taskId: task.id,
                toolName: 'read_file',
                argumentsJson: '{}',
                startedAt: DateTime.now(),
              ),
            );
        await database
            .into(database.taskArtifacts)
            .insert(
              TaskArtifactsCompanion.insert(
                id: 'artifact-1',
                taskId: task.id,
                kind: 'file',
                createdAt: DateTime.now(),
              ),
            );
        await database
            .into(database.fileSnapshots)
            .insert(
              FileSnapshotsCompanion.insert(
                id: 'snapshot-1',
                taskId: task.id,
                originalPath: 'notes.txt',
                snapshotPath: '/snapshots/notes.txt',
                createdAt: DateTime.now(),
              ),
            );

        expect(await tasks.delete(task.id), 1);

        expect(await database.select(database.agentEvents).get(), isEmpty);
        expect(await database.select(database.agentToolCalls).get(), isEmpty);
        expect(await database.select(database.taskArtifacts).get(), isEmpty);
        expect(await database.select(database.fileSnapshots).get(), isEmpty);
      },
    );

    test(
      'deleting a conversation nulls the task link but keeps the task',
      () async {
        final workspaces = container.read(workspaceRepositoryProvider);
        final tasks = container.read(agentTaskRepositoryProvider);
        final workspace = await workspaces.add(
          name: 'Workspace',
          rootUri: 'content://tree/workspace',
        );
        await database.conversationDao.insertConversation(
          ConversationsCompanion.insert(
            id: 'conversation-1',
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ),
        );
        final task = await tasks.create(
          userRequest: 'Chat task',
          workspaceId: workspace.id,
          conversationId: 'conversation-1',
        );

        await (database.delete(
          database.conversations,
        )..where((t) => t.id.equals('conversation-1'))).go();

        final stored = await tasks.findById(task.id);
        expect(stored, isNotNull);
        expect(stored!.conversationId, isNull);
      },
    );
  });
}
