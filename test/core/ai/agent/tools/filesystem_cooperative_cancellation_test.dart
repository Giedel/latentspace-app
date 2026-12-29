import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/tool_cancellation.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';

import '../../../../helpers/filesystem_tool_test_context.dart';
import '../../../../helpers/gated_file_system.dart';

void main() {
  late FilesystemToolTestContext context;

  setUp(() async {
    context = await FilesystemToolTestContext.create();
  });

  tearDown(() async {
    await context.dispose();
  });

  ToolContext contextWith(GatedFileSystem fileSystem, ToolCancellation token) {
    return ToolContext(
      fileSystem: fileSystem,
      snapshots: context.snapshots,
      filesystemActions: context.filesystemActions,
      taskId: context.taskId,
      workspaceId: context.workspaceId,
      cancellation: token,
    );
  }

  group('search_files', () {
    test('stops between file reads when cancelled', () async {
      await context.fileSystem.writeText('a.txt', 'needle');
      await context.fileSystem.writeText('b.txt', 'needle');
      final token = ToolCancellation();
      final gated = GatedFileSystem(context.fileSystem);
      var cancelledOnce = false;
      gated.afterReadText = (_) async {
        if (cancelledOnce) return;
        cancelledOnce = true;
        token.cancel();
      };

      await expectLater(
        context.executor.execute(
          toolName: 'search_files',
          arguments: const {'query': 'needle', 'mode': 'content'},
          context: contextWith(gated, token),
        ),
        throwsA(isA<ToolCancelledException>()),
      );
      expect(gated.textReads, 1);
    });
  });

  group('create_file', () {
    test('cancelling after the snapshot leaves the file unchanged', () async {
      await context.fileSystem.writeText('a.txt', 'old');
      final token = ToolCancellation();
      final gated = GatedFileSystem(context.fileSystem);
      gated.afterStat = (_) async {
        if (!token.isCancelled) {
          token.cancel();
        }
      };

      await expectLater(
        context.executor.execute(
          toolName: 'create_file',
          arguments: const {
            'path': 'a.txt',
            'content': 'new',
            'overwrite': true,
          },
          context: contextWith(gated, token),
          approvalState: ApprovalState.approved,
        ),
        throwsA(isA<ToolCancelledException>()),
      );

      expect(await context.fileSystem.readText('a.txt'), 'old');
      expect(
        await context.database.fileSnapshotDao.getForTask(context.taskId),
        hasLength(1),
      );
    });
  });

  group('organize_files', () {
    test(
      'an in-flight move finishes after cancellation is requested',
      () async {
        await context.fileSystem.writeText('source.txt', 'content');
        final token = ToolCancellation();
        final gated = GatedFileSystem(context.fileSystem);
        final moveStarted = Completer<void>();
        final releaseMove = Completer<void>();
        gated.beforeMove = () async {
          if (!moveStarted.isCompleted) {
            moveStarted.complete();
          }
          await releaseMove.future;
        };

        final future = context.executor.execute(
          toolName: 'organize_files',
          arguments: const {
            'operation': 'move',
            'source': 'source.txt',
            'destination': 'dest.txt',
          },
          context: contextWith(gated, token),
          approvalState: ApprovalState.approved,
        );

        await moveStarted.future;
        token.cancel();
        releaseMove.complete();
        final result = await future;

        expect(result.toJson()['operation'], 'move');
        expect(await context.fileSystem.exists('source.txt'), isFalse);
        expect(await context.fileSystem.readText('dest.txt'), 'content');
        expect(gated.moves, 1);
      },
    );
  });
}
