import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/filesystem_tools.dart';
import 'package:latentspace/core/ai/agent/tools/tool_cancellation.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';
import 'package:latentspace/core/ai/agent/tools/tool_executor.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/daos/domain_action_journal_dao.dart';
import 'package:latentspace/core/filesystem/filesystem_action_journal.dart';
import 'package:latentspace/core/filesystem/filesystem_action_state.dart';

import '../../../../helpers/filesystem_tool_test_context.dart';
import '../../../../helpers/gated_file_system.dart';

class _HookJournalDao extends DomainActionJournalDao {
  _HookJournalDao(super.db, {this.afterInsert});

  final Future<void> Function()? afterInsert;

  @override
  Future<void> insertEntry(DomainActionJournalCompanion entry) async {
    await super.insertEntry(entry);
    await afterInsert?.call();
  }
}

void main() {
  late FilesystemToolTestContext context;

  setUp(() async {
    context = await FilesystemToolTestContext.create();
  });

  tearDown(() async {
    await context.dispose();
  });

  Future<List<DomainActionJournalEntry>> entries() =>
      context.database.domainActionJournalDao.getForTask(context.taskId);

  ToolContext contextWithoutJournal() => ToolContext(
    fileSystem: context.fileSystem,
    snapshots: context.snapshots,
    taskId: context.taskId,
    workspaceId: context.workspaceId,
  );

  ToolExecutor executor() =>
      ToolExecutor(registry: createFilesystemToolRegistry());

  group('mandatory journaling', () {
    test('create_file stops before writing without a journal', () async {
      await expectLater(
        executor().execute(
          toolName: 'create_file',
          arguments: const {'path': 'a.txt', 'content': 'x'},
          context: contextWithoutJournal(),
          approvalState: ApprovalState.approved,
        ),
        throwsA(isA<ToolExecutionException>()),
      );
      expect(await context.fileSystem.exists('a.txt'), isFalse);
      expect(await entries(), isEmpty);
    });

    test('edit_file stops before writing without a journal', () async {
      await context.fileSystem.writeText('a.txt', 'old');

      await expectLater(
        executor().execute(
          toolName: 'edit_file',
          arguments: const {
            'path': 'a.txt',
            'old_text': 'old',
            'new_text': 'new',
          },
          context: contextWithoutJournal(),
          approvalState: ApprovalState.approved,
        ),
        throwsA(isA<ToolExecutionException>()),
      );
      expect(await context.fileSystem.readText('a.txt'), 'old');
      expect(await entries(), isEmpty);
    });

    test('organize_files stops before deleting without a journal', () async {
      await context.fileSystem.writeText('a.txt', 'keep');

      await expectLater(
        executor().execute(
          toolName: 'organize_files',
          arguments: const {'operation': 'delete', 'path': 'a.txt'},
          context: contextWithoutJournal(),
          approvalState: ApprovalState.approved,
        ),
        throwsA(isA<ToolExecutionException>()),
      );
      expect(await context.fileSystem.readText('a.txt'), 'keep');
      expect(await entries(), isEmpty);
    });
  });

  group('journaled mutations', () {
    test('create_file records the expected content', () async {
      await context.runApproved('create_file', {
        'path': 'notes/a.txt',
        'content': 'hello',
        'create_parents': true,
      });

      final entry = (await entries()).single;
      expect(entry.domain, 'filesystem');
      expect(entry.action, 'write');
      expect(entry.targetId, 'notes/a.txt');
      final expected = FilesystemExpectedManifest.decode(
        entry.expectedStateJson,
      );
      expect(
        expected.paths.map((path) => path.path),
        containsAll(['notes', 'notes/a.txt']),
      );
    });

    test('edit_file records prior and expected state', () async {
      await context.fileSystem.writeText('a.txt', 'old');

      await context.runApproved('edit_file', {
        'path': 'a.txt',
        'old_text': 'old',
        'new_text': 'new',
      });

      final entry = (await entries()).single;
      expect(entry.action, 'edit');
      final prior = FilesystemPriorManifest.decode(entry.priorStateJson!);
      expect(prior.paths.single.state.kind, FilesystemEntryKind.file);
    });

    test('move records both sides', () async {
      await context.fileSystem.writeText('source.txt', 'content');

      await context.runApproved('organize_files', {
        'operation': 'move',
        'source': 'source.txt',
        'destination': 'dest.txt',
      });

      final entry = (await entries()).single;
      expect(entry.action, 'move');
      expect(entry.targetId, 'source.txt');
    });

    test('copy records the destination', () async {
      await context.fileSystem.writeText('source.txt', 'content');

      await context.runApproved('organize_files', {
        'operation': 'copy',
        'source': 'source.txt',
        'destination': 'copy.txt',
      });

      final entry = (await entries()).single;
      expect(entry.action, 'copy');
      expect(entry.targetId, 'copy.txt');
    });

    test('delete records the tree', () async {
      await context.fileSystem.writeText('tree/a.txt', 'a', createParents: true);

      await context.runApproved('organize_files', {
        'operation': 'delete',
        'path': 'tree',
        'recursive': true,
      });

      final entry = (await entries()).single;
      expect(entry.action, 'delete');
      final expected = FilesystemExpectedManifest.decode(
        entry.expectedStateJson,
      );
      expect(
        expected.paths.map((path) => path.path),
        containsAll(['tree', 'tree/a.txt']),
      );
    });

    test('create_directory records nothing when it already exists', () async {
      await context.fileSystem.createDirectory('exists');

      await context.runApproved('organize_files', {
        'operation': 'create_directory',
        'path': 'exists',
      });

      expect(await entries(), isEmpty);
    });
  });

  group('verification and cancellation', () {
    test('a change that does not match the expected state fails', () async {
      final gated = GatedFileSystem(context.fileSystem);
      gated.afterWriteText = (path) async {
        await context.fileSystem.writeText(path, 'tampered');
      };

      await expectLater(
        executor().execute(
          toolName: 'create_file',
          arguments: const {'path': 'a.txt', 'content': 'intended'},
          context: ToolContext(
            fileSystem: gated,
            snapshots: context.snapshots,
            filesystemActions: context.filesystemActions,
            taskId: context.taskId,
            workspaceId: context.workspaceId,
          ),
          approvalState: ApprovalState.approved,
        ),
        throwsA(isA<ToolExecutionException>()),
      );
      expect(await context.fileSystem.readText('a.txt'), 'tampered');
      final entry = (await entries()).single;
      expect(entry.status, JournalEntryStatus.failed);
    });

    test(
      'cancellation after journaling leaves the file unchanged and the entry pending',
      () async {
        final token = ToolCancellation();
        final hooking = FilesystemActionJournal(
          fileSystem: context.fileSystem,
          snapshots: context.snapshots,
          journal: _HookJournalDao(
            context.database,
            afterInsert: () async => token.cancel(),
          ),
          workspaceId: context.workspaceId,
        );

        await expectLater(
          executor().execute(
            toolName: 'create_file',
            arguments: const {'path': 'a.txt', 'content': 'x'},
            context: ToolContext(
              fileSystem: context.fileSystem,
              snapshots: context.snapshots,
              filesystemActions: hooking,
              taskId: context.taskId,
              workspaceId: context.workspaceId,
              cancellation: token,
            ),
            approvalState: ApprovalState.approved,
          ),
          throwsA(isA<ToolCancelledException>()),
        );
        expect(await context.fileSystem.exists('a.txt'), isFalse);
        final entry = (await entries()).single;
        expect(entry.status, JournalEntryStatus.pending);
      },
    );
  });
}
