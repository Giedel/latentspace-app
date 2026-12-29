import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/filesystem/file_snapshot_service.dart';
import 'package:latentspace/core/filesystem/filesystem_action_state.dart';
import 'package:latentspace/core/filesystem/filesystem_reversal_handler.dart';
import 'package:latentspace/core/filesystem/fnv1a_checksum.dart';
import 'package:latentspace/core/reversal/journal_reversal_service.dart';
import 'package:latentspace/core/reversal/reversal_handler.dart';
import 'package:latentspace/core/reversal/reversal_handler_registry.dart';

import '../../helpers/filesystem_tool_test_context.dart';
import '../../helpers/gated_file_system.dart';

void main() {
  late FilesystemToolTestContext context;
  late FilesystemReversalHandler handler;

  setUp(() async {
    context = await FilesystemToolTestContext.create();
    handler = FilesystemReversalHandler(
      fileSystem: context.fileSystem,
      snapshots: context.snapshots,
      workspaceId: context.workspaceId,
    );
  });

  tearDown(() async {
    await context.dispose();
  });

  Future<DomainActionJournalEntry> latestEntry() async =>
      (await context.database.domainActionJournalDao.getForTask(context.taskId))
          .last;

  JournalReversalService serviceWith(List<ReversalHandler> handlers) =>
      JournalReversalService(
        journal: context.database.domainActionJournalDao,
        reports: context.database.reversalFailureReportDao,
        handlers: ReversalHandlerRegistry(handlers),
      );

  group('created paths', () {
    test('removes a task-created file', () async {
      await context.runApproved('create_file', {
        'path': 'a.txt',
        'content': 'hello',
      });

      final result = await handler.reverse(await latestEntry());

      expect(result.outcome, ReversalOutcome.reversed);
      expect(await context.fileSystem.exists('a.txt'), isFalse);
    });

    test('keeps a file the user changed', () async {
      await context.runApproved('create_file', {
        'path': 'a.txt',
        'content': 'hello',
      });
      await context.fileSystem.writeText('a.txt', 'user change');

      final result = await handler.reverse(await latestEntry());

      expect(result.outcome, ReversalOutcome.skipped);
      expect(result.reasonCode, 'state_changed');
      expect(await context.fileSystem.readText('a.txt'), 'user change');
    });

    test('keeps a created directory that is no longer empty', () async {
      await context.runApproved('organize_files', {
        'operation': 'create_directory',
        'path': 'new',
      });
      await context.fileSystem.writeText('new/user.txt', 'user');

      final result = await handler.reverse(await latestEntry());

      expect(result.outcome, ReversalOutcome.skipped);
      expect(await context.fileSystem.readText('new/user.txt'), 'user');
    });

    test('removes an empty created directory', () async {
      await context.runApproved('organize_files', {
        'operation': 'create_directory',
        'path': 'one/two',
      });

      final result = await handler.reverse(await latestEntry());

      expect(result.outcome, ReversalOutcome.reversed);
      expect(await context.fileSystem.exists('one'), isFalse);
    });
  });

  group('modified paths', () {
    test('restores overwritten file content', () async {
      await context.fileSystem.writeText('a.txt', 'old');
      await context.runApproved('create_file', {
        'path': 'a.txt',
        'content': 'new',
        'overwrite': true,
      });

      final result = await handler.reverse(await latestEntry());

      expect(result.outcome, ReversalOutcome.reversed);
      expect(await context.fileSystem.readText('a.txt'), 'old');
    });

    test('restores an edited file', () async {
      await context.fileSystem.writeText('a.txt', 'original');
      await context.runApproved('edit_file', {
        'path': 'a.txt',
        'old_text': 'original',
        'new_text': 'edited',
      });

      final result = await handler.reverse(await latestEntry());

      expect(result.outcome, ReversalOutcome.reversed);
      expect(await context.fileSystem.readText('a.txt'), 'original');
    });

    test('reverses two edits newest-first through the service', () async {
      await context.fileSystem.writeText('a.txt', 'v0');
      await context.runApproved('edit_file', {
        'path': 'a.txt',
        'old_text': 'v0',
        'new_text': 'v1',
      });
      await context.runApproved('edit_file', {
        'path': 'a.txt',
        'old_text': 'v1',
        'new_text': 'v2',
      });

      final summary = await serviceWith([handler])
          .reverseTaskActions(taskId: context.taskId);

      expect(summary.reversed, 2);
      expect(await context.fileSystem.readText('a.txt'), 'v0');
    });
  });

  group('deleted paths', () {
    test('restores a deleted file', () async {
      await context.fileSystem.writeText('a.txt', 'content');
      await context.runApproved('organize_files', {
        'operation': 'delete',
        'path': 'a.txt',
      });

      final result = await handler.reverse(await latestEntry());

      expect(result.outcome, ReversalOutcome.reversed);
      expect(await context.fileSystem.readText('a.txt'), 'content');
    });

    test('restores a deleted directory tree', () async {
      await context.fileSystem.writeText(
        'tree/a.txt',
        'a',
        createParents: true,
      );
      await context.fileSystem.writeText(
        'tree/sub/b.txt',
        'b',
        createParents: true,
      );
      await context.fileSystem.createDirectory('tree/empty/nested');
      await context.runApproved('organize_files', {
        'operation': 'delete',
        'path': 'tree',
        'recursive': true,
      });

      final result = await handler.reverse(await latestEntry());

      expect(result.outcome, ReversalOutcome.reversed);
      expect(await context.fileSystem.readText('tree/a.txt'), 'a');
      expect(await context.fileSystem.readText('tree/sub/b.txt'), 'b');
      expect(
        (await context.fileSystem.stat('tree/empty/nested')).isDirectory,
        isTrue,
      );
    });

    test('keeps a path the user recreated', () async {
      await context.fileSystem.writeText('a.txt', 'content');
      await context.runApproved('organize_files', {
        'operation': 'delete',
        'path': 'a.txt',
      });
      await context.fileSystem.writeText('a.txt', 'user');

      final result = await handler.reverse(await latestEntry());

      expect(result.outcome, ReversalOutcome.skipped);
      expect(await context.fileSystem.readText('a.txt'), 'user');
    });
  });

  group('moves and copies', () {
    test('restores the source and removes the destination of a move', () async {
      await context.fileSystem.writeText('source.txt', 'content');
      await context.runApproved('organize_files', {
        'operation': 'move',
        'source': 'source.txt',
        'destination': 'dest.txt',
      });

      final result = await handler.reverse(await latestEntry());

      expect(result.outcome, ReversalOutcome.reversed);
      expect(await context.fileSystem.readText('source.txt'), 'content');
      expect(await context.fileSystem.exists('dest.txt'), isFalse);
    });

    test('restores both sides of an overwriting move', () async {
      await context.fileSystem.writeText('source.txt', 'source');
      await context.fileSystem.writeText('dest.txt', 'destination');
      await context.runApproved('organize_files', {
        'operation': 'move',
        'source': 'source.txt',
        'destination': 'dest.txt',
        'overwrite': true,
      });

      final result = await handler.reverse(await latestEntry());

      expect(result.outcome, ReversalOutcome.reversed);
      expect(await context.fileSystem.readText('source.txt'), 'source');
      expect(await context.fileSystem.readText('dest.txt'), 'destination');
    });

    test('handles a move whose destination was removed', () async {
      await context.fileSystem.writeText('source.txt', 'content');
      await context.runApproved('organize_files', {
        'operation': 'move',
        'source': 'source.txt',
        'destination': 'dest.txt',
      });
      await context.fileSystem.delete('dest.txt');

      final result = await handler.reverse(await latestEntry());

      expect(result.outcome, ReversalOutcome.reversed);
      expect(await context.fileSystem.readText('source.txt'), 'content');
    });

    test('removes a copied file', () async {
      await context.fileSystem.writeText('source.txt', 'content');
      await context.runApproved('organize_files', {
        'operation': 'copy',
        'source': 'source.txt',
        'destination': 'copy.txt',
      });

      final result = await handler.reverse(await latestEntry());

      expect(result.outcome, ReversalOutcome.reversed);
      expect(await context.fileSystem.exists('copy.txt'), isFalse);
      expect(await context.fileSystem.readText('source.txt'), 'content');
    });

    test('restores an overwritten copy destination', () async {
      await context.fileSystem.writeText('source.txt', 'source');
      await context.fileSystem.writeText('dest.txt', 'destination');
      await context.runApproved('organize_files', {
        'operation': 'copy',
        'source': 'source.txt',
        'destination': 'dest.txt',
        'overwrite': true,
      });

      final result = await handler.reverse(await latestEntry());

      expect(result.outcome, ReversalOutcome.reversed);
      expect(await context.fileSystem.readText('dest.txt'), 'destination');
    });
  });

  group('ordering', () {
    test('restores directory parents before children', () async {
      await context.fileSystem.writeText(
        'tree/a.txt',
        'a',
        createParents: true,
      );
      await context.fileSystem.writeText(
        'tree/sub/b.txt',
        'b',
        createParents: true,
      );
      await context.runApproved('organize_files', {
        'operation': 'delete',
        'path': 'tree',
        'recursive': true,
      });
      final entry = await latestEntry();

      final gated = GatedFileSystem(context.fileSystem);
      final ordered = FilesystemReversalHandler(
        fileSystem: gated,
        snapshots: FileSnapshotService(
          fileSystem: gated,
          storage: context.snapshots.storage,
          dao: context.snapshots.dao,
        ),
        workspaceId: context.workspaceId,
      );

      expect((await ordered.reverse(entry)).outcome, ReversalOutcome.reversed);
      final mkdirTree = gated.calls.indexOf('mkdir:tree');
      final mkdirSub = gated.calls.indexOf('mkdir:tree/sub');
      final writeA = gated.calls.indexOf('write:tree/a.txt');
      final writeB = gated.calls.indexOf('write:tree/sub/b.txt');
      expect(mkdirTree, isNonNegative);
      expect(mkdirSub, isNonNegative);
      expect(writeA, isNonNegative);
      expect(writeB, isNonNegative);
      expect(mkdirTree, lessThan(mkdirSub));
      expect(mkdirTree, lessThan(writeA));
      expect(mkdirSub, lessThan(writeB));
    });

    test('restores moved content before removing the destination', () async {
      await context.fileSystem.writeText('source.txt', 'content');
      await context.runApproved('organize_files', {
        'operation': 'move',
        'source': 'source.txt',
        'destination': 'dest.txt',
      });
      final entry = await latestEntry();

      final gated = GatedFileSystem(context.fileSystem);
      final ordered = FilesystemReversalHandler(
        fileSystem: gated,
        snapshots: FileSnapshotService(
          fileSystem: gated,
          storage: context.snapshots.storage,
          dao: context.snapshots.dao,
        ),
        workspaceId: context.workspaceId,
      );

      expect((await ordered.reverse(entry)).outcome, ReversalOutcome.reversed);
      final restore = gated.calls.indexOf('write:source.txt');
      final remove = gated.calls.indexOf('delete:dest.txt');
      expect(restore, isNonNegative);
      expect(remove, isNonNegative);
      expect(restore, lessThan(remove));
    });
  });

  group('safety', () {
    test('is idempotent when run twice', () async {
      await context.fileSystem.writeText('a.txt', 'old');
      await context.runApproved('create_file', {
        'path': 'a.txt',
        'content': 'new',
        'overwrite': true,
      });
      final entry = await latestEntry();

      expect((await handler.reverse(entry)).outcome, ReversalOutcome.reversed);
      expect((await handler.reverse(entry)).outcome, ReversalOutcome.reversed);
      expect(await context.fileSystem.readText('a.txt'), 'old');
    });

    test('preserves a damaged snapshot entry for recovery', () async {
      await context.fileSystem.writeText('a.txt', 'content');
      await context.runApproved('organize_files', {
        'operation': 'delete',
        'path': 'a.txt',
      });
      final entry = await latestEntry();
      final snapshot = (await context.database.fileSnapshotDao.getForTask(
        context.taskId,
      )).single;
      await File(snapshot.snapshotPath).writeAsString('tampered');

      final summary = await serviceWith([handler])
          .reverseTaskActions(taskId: context.taskId);

      expect(summary.failed, 1);
      final preserved = await context.database.domainActionJournalDao.findById(
        entry.id,
      );
      expect(preserved!.status, JournalEntryStatus.failed);
      expect(preserved.resolvedAt, isNull);
      expect(await context.fileSystem.exists('a.txt'), isFalse);
      final report =
          (await context.database.reversalFailureReportDao.getForTask(
            context.taskId,
          )).single;
      expect(report.outcome, 'failed');
    });

    test('rejects a snapshot owned by another task', () async {
      final otherTask = await AgentTaskRepository(context.database.agentTaskDao)
          .create(userRequest: 'Other task', workspaceId: context.workspaceId);
      await context.fileSystem.writeText('foreign.txt', 'foreign');
      final foreignSnapshot = await context.snapshots.capture(
        taskId: otherTask.id,
        workspaceId: context.workspaceId,
        path: 'foreign.txt',
      );
      final prior = FilesystemPriorManifest(
        workspaceId: context.workspaceId,
        paths: [
          FilesystemPriorPath(
            path: 'foreign.txt',
            state: FilesystemEntryState(
              kind: FilesystemEntryKind.file,
              checksum: foreignSnapshot.checksum,
            ),
            snapshotId: foreignSnapshot.id,
          ),
        ],
      );
      final expected = FilesystemExpectedManifest(
        workspaceId: context.workspaceId,
        paths: const [
          FilesystemExpectedPath(
            path: 'foreign.txt',
            state: FilesystemEntryState.missing(),
          ),
        ],
      );
      await context.database.domainActionJournalDao.insertEntry(
        DomainActionJournalCompanion.insert(
          id: 'foreign-entry',
          taskId: context.taskId,
          domain: 'filesystem',
          action: 'delete',
          targetId: 'foreign.txt',
          priorStateJson: Value(prior.encode()),
          expectedStateJson: expected.encode(),
          createdAt: DateTime.utc(2026, 1, 1),
          updatedAt: DateTime.utc(2026, 1, 1),
        ),
      );
      final entry = await context.database.domainActionJournalDao.findById(
        'foreign-entry',
      );

      final result = await handler.reverse(entry!);

      expect(result.outcome, ReversalOutcome.failed);
      expect(result.reasonCode, 'invalid_state');
      expect(await context.fileSystem.readText('foreign.txt'), 'foreign');
    });

    test('rejects an unparseable manifest', () async {
      await context.database.domainActionJournalDao.insertEntry(
        DomainActionJournalCompanion.insert(
          id: 'bad-entry',
          taskId: context.taskId,
          domain: 'filesystem',
          action: 'write',
          targetId: 'a.txt',
          priorStateJson: const Value('not json'),
          expectedStateJson: '{}',
          createdAt: DateTime.utc(2026, 1, 1),
          updatedAt: DateTime.utc(2026, 1, 1),
        ),
      );
      final entry = await context.database.domainActionJournalDao.findById(
        'bad-entry',
      );

      final result = await handler.reverse(entry!);

      expect(result.outcome, ReversalOutcome.failed);
      expect(result.reasonCode, 'invalid_state');
    });

    test('rejects a path that escapes the workspace', () async {
      final prior = jsonEncode({
        'version': 1,
        'workspaceId': context.workspaceId,
        'paths': [
          {'path': '../escape.txt', 'kind': 'missing'},
        ],
      });
      final expected = jsonEncode({
        'version': 1,
        'workspaceId': context.workspaceId,
        'paths': [
          {'path': '../escape.txt', 'kind': 'missing'},
        ],
      });
      await context.database.domainActionJournalDao.insertEntry(
        DomainActionJournalCompanion.insert(
          id: 'escape-entry',
          taskId: context.taskId,
          domain: 'filesystem',
          action: 'write',
          targetId: '../escape.txt',
          priorStateJson: Value(prior),
          expectedStateJson: expected,
          createdAt: DateTime.utc(2026, 1, 1),
          updatedAt: DateTime.utc(2026, 1, 1),
        ),
      );
      final entry = await context.database.domainActionJournalDao.findById(
        'escape-entry',
      );

      final result = await handler.reverse(entry!);

      expect(result.outcome, ReversalOutcome.failed);
      expect(result.reasonCode, 'invalid_state');
    });
  });

  group('partial reversal safety', () {
    test('a conflict after a restored deleted path is a failure', () async {
      await context.fileSystem.writeText(
        'tree/a.txt',
        'a',
        createParents: true,
      );
      await context.fileSystem.writeText('tree/b.txt', 'b');
      await context.runApproved('organize_files', {
        'operation': 'delete',
        'path': 'tree',
        'recursive': true,
      });
      await context.fileSystem.writeText(
        'tree/b.txt',
        'user',
        createParents: true,
      );
      final entry = await latestEntry();

      final summary = await serviceWith([handler])
          .reverseTaskActions(taskId: context.taskId);

      expect(summary.failed, 1);
      expect(await context.fileSystem.readText('tree/a.txt'), 'a');
      expect(await context.fileSystem.readText('tree/b.txt'), 'user');
      final preserved = await context.database.domainActionJournalDao.findById(
        entry.id,
      );
      expect(preserved!.status, JournalEntryStatus.failed);
      expect(preserved.resolvedAt, isNull);
    });

    test('a conflict after a restored overwritten path is a failure', () async {
      await context.fileSystem.writeText('a.txt', 'a-old');
      await context.fileSystem.writeText('b.txt', 'b-old');
      final snapshotA = await context.snapshots.capture(
        taskId: context.taskId,
        workspaceId: context.workspaceId,
        path: 'a.txt',
      );
      final snapshotB = await context.snapshots.capture(
        taskId: context.taskId,
        workspaceId: context.workspaceId,
        path: 'b.txt',
      );
      await context.fileSystem.writeText('a.txt', 'a-new');
      await context.fileSystem.writeText('b.txt', 'b-user');

      final prior = FilesystemPriorManifest(
        workspaceId: context.workspaceId,
        paths: [
          FilesystemPriorPath(
            path: 'a.txt',
            state: FilesystemEntryState(
              kind: FilesystemEntryKind.file,
              checksum: snapshotA.checksum,
            ),
            snapshotId: snapshotA.id,
          ),
          FilesystemPriorPath(
            path: 'b.txt',
            state: FilesystemEntryState(
              kind: FilesystemEntryKind.file,
              checksum: snapshotB.checksum,
            ),
            snapshotId: snapshotB.id,
          ),
        ],
      );
      final expected = FilesystemExpectedManifest(
        workspaceId: context.workspaceId,
        paths: [
          FilesystemExpectedPath(
            path: 'a.txt',
            state: FilesystemEntryState(
              kind: FilesystemEntryKind.file,
              checksum: Fnv1aChecksum.ofBytes(utf8.encode('a-new')),
            ),
          ),
          FilesystemExpectedPath(
            path: 'b.txt',
            state: FilesystemEntryState(
              kind: FilesystemEntryKind.file,
              checksum: Fnv1aChecksum.ofBytes(utf8.encode('b-new')),
            ),
          ),
        ],
      );
      await context.database.domainActionJournalDao.insertEntry(
        DomainActionJournalCompanion.insert(
          id: 'mixed-modified',
          taskId: context.taskId,
          domain: 'filesystem',
          action: 'write',
          targetId: 'a.txt',
          priorStateJson: Value(prior.encode()),
          expectedStateJson: expected.encode(),
          createdAt: DateTime.utc(2026, 1, 1),
          updatedAt: DateTime.utc(2026, 1, 1),
        ),
      );

      final summary = await serviceWith([handler])
          .reverseTaskActions(taskId: context.taskId);

      expect(summary.failed, 1);
      expect(await context.fileSystem.readText('a.txt'), 'a-old');
      expect(await context.fileSystem.readText('b.txt'), 'b-user');
      final preserved = await context.database.domainActionJournalDao.findById(
        'mixed-modified',
      );
      expect(preserved!.status, JournalEntryStatus.failed);
    });

    test('a conflict after a removed created path is a failure', () async {
      await context.runApproved('organize_files', {
        'operation': 'create_directory',
        'path': 'one/two',
      });
      await context.fileSystem.writeText('one/user.txt', 'user');
      final entry = await latestEntry();

      final summary = await serviceWith([handler])
          .reverseTaskActions(taskId: context.taskId);

      expect(summary.failed, 1);
      expect(await context.fileSystem.exists('one/two'), isFalse);
      expect(await context.fileSystem.readText('one/user.txt'), 'user');
      final preserved = await context.database.domainActionJournalDao.findById(
        entry.id,
      );
      expect(preserved!.status, JournalEntryStatus.failed);
    });

    test('a conflict before any change is skipped', () async {
      await context.runApproved('create_file', {
        'path': 'a.txt',
        'content': 'hello',
      });
      await context.fileSystem.writeText('a.txt', 'user');

      final result = await handler.reverse(await latestEntry());

      expect(result.outcome, ReversalOutcome.skipped);
    });
  });
}
