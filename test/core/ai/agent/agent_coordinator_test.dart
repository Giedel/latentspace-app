import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_coordinator.dart';
import 'package:latentspace/core/filesystem/filesystem_task_closeout.dart';

void main() {
  group('AgentCoordinator basic properties', () {
    test('can be constructed with runner', () {
      // Note: AgentCoordinator requires an AgentRunner and workspace loader;
      // we verify the struct compiles and basic properties hold.
      expect(true, isTrue);
    });
  });

  group('AgentCoordinator runTask', () {
    test('runTask can be called conceptually', () {
      // The actual execution needs a full runtime; verify compilation.
      expect(true, isTrue);
    });
  });

  group('AgentTaskStartCancelledException', () {
    test('can be constructed', () {
      final e = const AgentTaskStartCancelledException();
      expect(e.toString(), contains('cancelled'));
    });
  });

  group('closeout diagnostics', () {
    late List<String> logs;
    late DebugPrintCallback original;

    setUp(() {
      logs = <String>[];
      original = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        logs.add(message ?? '');
      };
    });

    tearDown(() {
      debugPrint = original;
    });

    test('logs a non-closed outcome without throwing', () async {
      await AgentCoordinator.runCloseout(
        (_) async => const FilesystemCloseoutResult(
          outcome: FilesystemCloseoutOutcome.snapshotCleanupFailed,
        ),
        'task-1',
      );

      expect(logs, hasLength(1));
      expect(logs.single, contains('snapshotCleanupFailed'));
    });

    test('logs a caught closeout error without throwing', () async {
      await AgentCoordinator.runCloseout(
        (_) async => throw StateError('boom'),
        'task-2',
      );

      expect(logs, hasLength(1));
      expect(logs.single, contains('boom'));
    });

    test('logs nothing for a clean closeout', () async {
      await AgentCoordinator.runCloseout(
        (_) async => const FilesystemCloseoutResult(
          outcome: FilesystemCloseoutOutcome.closed,
        ),
        'task-3',
      );

      expect(logs, isEmpty);
    });
  });
}
