import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/workspace_repository.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late WorkspaceRepository repository;
  late AgentTaskRepository taskRepository;

  setUp(() {
    database = createTestDatabase();
    repository = WorkspaceRepository(database.workspaceDao);
    taskRepository = AgentTaskRepository(database.agentTaskDao);
  });

  tearDown(() async {
    await database.close();
  });

  group('WorkspaceRepository', () {
    test('adds and lists workspaces', () async {
      final first = await repository.add(
        name: 'Notes',
        rootUri: 'content://com.android.externalstorage.documents/tree/notes',
      );
      final second = await repository.add(
        name: 'Projects',
        rootUri:
            'content://com.android.externalstorage.documents/tree/projects',
      );

      final all = await repository.getAll();
      expect(all.map((w) => w.name), containsAll(['Notes', 'Projects']));
      expect(all, hasLength(2));
      expect(first.id, isNotEmpty);
      expect(second.rootUri, contains('projects'));
    });

    test('trims input and rejects empty values', () async {
      final workspace = await repository.add(
        name: '  Documents  ',
        rootUri: '  content://tree/documents  ',
      );
      expect(workspace.name, 'Documents');
      expect(workspace.rootUri, 'content://tree/documents');

      await expectLater(
        repository.add(name: '   ', rootUri: 'content://tree/other'),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        repository.add(name: 'Other', rootUri: '   '),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('rejects a duplicate root URI', () async {
      await repository.add(name: 'Notes', rootUri: 'content://tree/notes');
      await expectLater(
        repository.add(name: 'Notes copy', rootUri: 'content://tree/notes'),
        throwsA(isA<WorkspaceAlreadyExistsException>()),
      );
    });

    test('concurrent adds of the same root URI reuse a single row', () async {
      Future<Object> attempt(String name) async {
        try {
          return await repository.add(
            name: name,
            rootUri: 'content://tree/shared',
          );
        } catch (error) {
          return error;
        }
      }

      final results = await Future.wait([attempt('First'), attempt('Second')]);

      expect(results.whereType<Workspace>(), hasLength(1));
      expect(
        results.whereType<WorkspaceAlreadyExistsException>(),
        hasLength(1),
      );
      expect(await repository.getAll(), hasLength(1));
    });

    test('renames a workspace', () async {
      final workspace = await repository.add(
        name: 'Old',
        rootUri: 'content://tree/notes',
      );

      expect(await repository.rename(workspace.id, 'New'), isTrue);
      final updated = await repository.findById(workspace.id);
      expect(updated?.name, 'New');
      expect(await repository.rename('missing-id', 'New'), isFalse);
    });

    test('removing a workspace preserves task history', () async {
      final workspace = await repository.add(
        name: 'Notes',
        rootUri: 'content://tree/notes',
      );
      final task = await taskRepository.create(
        userRequest: 'Summarize my notes',
        workspaceId: workspace.id,
        workspaceLabel: workspace.name,
      );

      expect(await repository.remove(workspace.id), 1);

      final reloaded = await taskRepository.findById(task.id);
      expect(reloaded, isNotNull);
      expect(reloaded!.workspaceId, isNull);
      expect(reloaded.workspaceLabel, 'Notes');
    });
  });
}
