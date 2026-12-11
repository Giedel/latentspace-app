import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_runner_models.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_engine.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/daos/agent_event_dao.dart';
import 'package:latentspace/core/database/daos/agent_task_dao.dart';
import 'package:latentspace/core/database/daos/agent_tool_call_dao.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/database/repositories/agent_event_repository.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';
import 'package:latentspace/core/database/repositories/workspace_repository.dart';
import 'package:latentspace/core/filesystem/file_snapshot_service.dart';
import 'package:latentspace/core/filesystem/snapshot_storage.dart';
import 'package:latentspace/core/filesystem/temp_directory_file_system.dart';
import 'package:latentspace/core/services/agent_workspace.dart';
import 'package:latentspace/core/services/agent_workspace_providers.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/agent/controllers/agent_task_session.dart';
import 'package:latentspace/features/agent/models/agent_task_session_state.dart';
import 'package:latentspace/features/agent/pages/agent_task_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../helpers/test_database.dart';

class _ScriptedEngine implements InferenceEngine {
  _ScriptedEngine(this._handlers);

  final List<Stream<String> Function(String prompt)> _handlers;
  final List<String> prompts = [];
  int _index = 0;
  bool cancelCalled = false;

  @override
  Future<void> loadModel(String modelPath) async {}

  @override
  Stream<String> generate(String prompt) {
    prompts.add(prompt);
    if (_index >= _handlers.length) {
      throw StateError('No scripted response for prompt #$_index');
    }
    return _handlers[_index++](prompt);
  }

  @override
  Future<void> cancel() async {
    cancelCalled = true;
  }

  @override
  Future<void> dispose() async {}
}

Stream<String> _emit(String text) => Stream.value(text);

String _understanding({
  String text = 'Do the task',
  List<String> actions = const ['Do it'],
  List<String> tools = const [],
}) {
  return jsonEncode({
    'understanding': text,
    'proposed_actions': actions,
    'allowed_tools': tools,
  });
}

String _toolCall(String tool, Map<String, Object?> arguments) {
  return jsonEncode({
    'type': 'tool_call',
    'tool': tool,
    'arguments': arguments,
  });
}

const _finalAnswer = '{"type":"final_answer","answer":"All done"}';

Future<void> _waitFor(
  ProviderContainer container,
  bool Function(AgentTaskSessionState state) predicate, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    if (predicate(container.read(agentTaskSessionProvider))) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  final state = container.read(agentTaskSessionProvider);
  fail('Timed out waiting for session state (phase: ${state.phase}).');
}

/// Waits until [predicate] holds for the session state without polling.
///
/// Completion is driven by Riverpod listener notifications; the timeout only
/// guards against a hung run.
Future<void> _awaitState(
  ProviderContainer container,
  bool Function(AgentTaskSessionState state) predicate,
) {
  if (predicate(container.read(agentTaskSessionProvider))) {
    return Future<void>.value();
  }
  final completer = Completer<void>();
  final subscription = container.listen(agentTaskSessionProvider, (_, next) {
    if (!completer.isCompleted && predicate(next)) {
      completer.complete();
    }
  });
  return completer.future
      .timeout(
        const Duration(seconds: 5),
        onTimeout: () {
          final state = container.read(agentTaskSessionProvider);
          throw TestFailure(
            'Timed out waiting for session state (phase: ${state.phase}).',
          );
        },
      )
      .whenComplete(subscription.close);
}

class _ControlledTaskRepository extends AgentTaskRepository {
  // ignore: use_super_parameters
  _ControlledTaskRepository(AgentTaskDao dao, this.controller) : super(dao);

  final StreamController<AgentTask?> controller;

  @override
  Stream<AgentTask?> watchById(String id) => controller.stream;
}

class _ControlledEventRepository extends AgentEventRepository {
  // ignore: use_super_parameters
  _ControlledEventRepository(AgentEventDao dao, this.controller) : super(dao);

  final StreamController<List<AgentEvent>> controller;

  @override
  Stream<List<AgentEvent>> watchForTask(String taskId, {int? attemptNumber}) =>
      controller.stream;
}

class _ControlledToolCallDao extends AgentToolCallDao {
  _ControlledToolCallDao(super.db, this.controller);

  final StreamController<List<AgentToolCall>> controller;

  @override
  Stream<List<AgentToolCall>> watchForTask(String taskId) => controller.stream;
}

/// Test-only seams that let a test deliver task/event/tool-call updates on
/// demand, so stale callbacks can be replayed deterministically.
class _ControlledStreams {
  _ControlledStreams(AppDatabase database)
    : taskRepository = _ControlledTaskRepository(
        database.agentTaskDao,
        StreamController<AgentTask?>.broadcast(sync: true),
      ),
      eventRepository = _ControlledEventRepository(
        database.agentEventDao,
        StreamController<List<AgentEvent>>.broadcast(sync: true),
      ),
      toolCallDao = _ControlledToolCallDao(
        database,
        StreamController<List<AgentToolCall>>.broadcast(sync: true),
      );

  final _ControlledTaskRepository taskRepository;
  final _ControlledEventRepository eventRepository;
  final _ControlledToolCallDao toolCallDao;

  void emitTask(AgentTask? task) => taskRepository.controller.add(task);

  void emitEvents(List<AgentEvent> events) =>
      eventRepository.controller.add(events);

  void emitToolCalls(List<AgentToolCall> calls) =>
      toolCallDao.controller.add(calls);

  Future<void> close() async {
    await taskRepository.controller.close();
    await eventRepository.controller.close();
    await toolCallDao.controller.close();
  }
}

void main() {
  late AppDatabase database;
  late Directory tempRoot;
  late AgentWorkspace workspace;
  late SettingsRepository settingsRepository;

  setUp(() async {
    database = createTestDatabase();
    tempRoot = await Directory.systemTemp.createTemp('latentspace_c3_');
    final workspaceDir = Directory(p.join(tempRoot.path, 'workspace'))
      ..createSync();
    final snapshotDir = Directory(p.join(tempRoot.path, 'snapshots'))
      ..createSync();
    final fileSystem = await TempDirectoryFileSystem.open(workspaceDir);
    final snapshots = FileSnapshotService(
      fileSystem: fileSystem,
      storage: await DirectorySnapshotStorage.open(snapshotDir),
      dao: database.fileSnapshotDao,
    );
    final row = await WorkspaceRepository(database.workspaceDao).add(
      name: 'Test Workspace',
      rootUri: await workspaceDir.resolveSymbolicLinks(),
    );
    workspace = AgentWorkspace(
      workspaceId: row.id,
      label: row.name,
      rootPath: workspaceDir.path,
      fileSystem: fileSystem,
      snapshots: snapshots,
    );
    settingsRepository = SettingsRepository(database.settingsDao);
  });

  tearDown(() async {
    await database.close();
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  ({ProviderContainer container, AgentTaskSession notifier}) buildSession(
    _ScriptedEngine engine,
  ) {
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        inferenceEngineProvider.overrideWithValue(engine),
        agentWorkspaceProvider.overrideWith((ref) async => workspace),
      ],
    );
    final subscription = container.listen(agentTaskSessionProvider, (_, _) {});
    addTearDown(subscription.close);
    addTearDown(container.dispose);
    return (
      container: container,
      notifier: container.read(agentTaskSessionProvider.notifier),
    );
  }

  ({
    ProviderContainer container,
    AgentTaskSession notifier,
    _ControlledStreams streams,
  })
  buildControlledSession(_ScriptedEngine engine) {
    final streams = _ControlledStreams(database);
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        inferenceEngineProvider.overrideWithValue(engine),
        agentWorkspaceProvider.overrideWith((ref) async => workspace),
        agentTaskRepositoryProvider.overrideWithValue(streams.taskRepository),
        agentEventRepositoryProvider.overrideWithValue(streams.eventRepository),
        agentToolCallDaoProvider.overrideWithValue(streams.toolCallDao),
      ],
    );
    final subscription = container.listen(agentTaskSessionProvider, (_, _) {});
    addTearDown(streams.close);
    addTearDown(subscription.close);
    addTearDown(container.dispose);
    return (
      container: container,
      notifier: container.read(agentTaskSessionProvider.notifier),
      streams: streams,
    );
  }

  test('empty submission is ignored', () async {
    final engine = _ScriptedEngine([]);
    final session = buildSession(engine);

    await session.notifier.submit('   ');

    expect(
      session.container.read(agentTaskSessionProvider).phase,
      AgentSessionPhase.idle,
    );
    expect(engine.prompts, isEmpty);
  });

  test('cancel while the workspace is provisioning prevents the run', () async {
    final workspaceCompleter = Completer<AgentWorkspace>();
    final engine = _ScriptedEngine([
      (_) => _emit(_understanding()),
      (_) => _emit(_finalAnswer),
    ]);
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        inferenceEngineProvider.overrideWithValue(engine),
        agentWorkspaceProvider.overrideWith((ref) => workspaceCompleter.future),
      ],
    );
    final subscription = container.listen(agentTaskSessionProvider, (_, _) {});
    addTearDown(subscription.close);
    addTearDown(container.dispose);
    final notifier = container.read(agentTaskSessionProvider.notifier);

    final future = notifier.submit('Do it');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(
      container.read(agentTaskSessionProvider).phase,
      AgentSessionPhase.submitting,
    );

    await notifier.cancel();
    workspaceCompleter.complete(workspace);
    await future;

    expect(
      container.read(agentTaskSessionProvider).phase,
      AgentSessionPhase.cancelled,
    );
    expect(engine.prompts, isEmpty);
  });

  test('a workspace provisioning failure can be retried', () async {
    var attempts = 0;
    final engine = _ScriptedEngine([
      (_) => _emit(_understanding()),
      (_) => _emit(_finalAnswer),
    ]);
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        inferenceEngineProvider.overrideWithValue(engine),
        agentWorkspaceProvider.overrideWith((ref) {
          attempts++;
          if (attempts == 1) {
            throw StateError('provisioning failed');
          }
          return workspace;
        }),
      ],
    );
    final subscription = container.listen(agentTaskSessionProvider, (_, _) {});
    addTearDown(subscription.close);
    addTearDown(container.dispose);
    final notifier = container.read(agentTaskSessionProvider.notifier);

    await notifier.submit('Do it');
    expect(
      container.read(agentTaskSessionProvider).phase,
      AgentSessionPhase.failed,
    );
    expect(attempts, 1);

    final future = notifier.submit('Do it again');
    await _waitFor(
      container,
      (s) => s.phase == AgentSessionPhase.awaitingUnderstanding,
    );
    notifier.approveUnderstanding();
    await future;

    expect(
      container.read(agentTaskSessionProvider).phase,
      AgentSessionPhase.completed,
    );
    expect(attempts, 2);
  });

  test(
    'submit waits for understanding, then completes after approval',
    () async {
      final engine = _ScriptedEngine([
        (_) => _emit(_understanding(text: 'Say hello')),
        (_) => _emit(_finalAnswer),
      ]);
      final session = buildSession(engine);
      final notifier = session.notifier;

      final future = notifier.submit('Say hello');
      await _waitFor(
        session.container,
        (s) => s.phase == AgentSessionPhase.awaitingUnderstanding,
      );

      expect(engine.prompts, hasLength(1));
      expect(
        session.container.read(agentTaskSessionProvider).proposal,
        isNotNull,
      );

      notifier.approveUnderstanding();
      await future;

      final state = session.container.read(agentTaskSessionProvider);
      expect(state.phase, AgentSessionPhase.completed);
      expect(state.finalAnswer, 'All done');
      expect(state.events, isNotEmpty);
      expect(state.events.first.eventType, AgentEventType.taskStarted);

      await _waitFor(
        session.container,
        (s) => s.taskStatus == AgentTaskStatus.completed,
      );
    },
  );

  test('no tool call is generated before understanding approval', () async {
    final engine = _ScriptedEngine([
      (_) => _emit(_understanding(tools: ['create_file'])),
      (_) => _emit(_toolCall('create_file', {'path': 'a.txt', 'content': 'x'})),
      (_) => _emit(_finalAnswer),
    ]);
    final session = buildSession(engine);
    final notifier = session.notifier;

    final future = notifier.submit('Create a.txt');
    await _waitFor(
      session.container,
      (s) => s.phase == AgentSessionPhase.awaitingUnderstanding,
    );

    expect(engine.prompts, hasLength(1));
    expect(session.container.read(agentTaskSessionProvider).toolCalls, isEmpty);

    await notifier.cancel();
    await future;

    expect(
      session.container.read(agentTaskSessionProvider).phase,
      AgentSessionPhase.cancelled,
    );
    expect(engine.prompts, hasLength(1));
  });

  test(
    'correction regenerates understanding and requires approval again',
    () async {
      final engine = _ScriptedEngine([
        (_) => _emit(_understanding(text: 'First understanding')),
        (_) => _emit(_understanding(text: 'Second understanding')),
        (_) => _emit(_finalAnswer),
      ]);
      final session = buildSession(engine);
      final notifier = session.notifier;

      final future = notifier.submit('Do something');
      await _waitFor(
        session.container,
        (s) => s.phase == AgentSessionPhase.awaitingUnderstanding,
      );
      final first = session.container.read(agentTaskSessionProvider).proposal;

      notifier.correctUnderstanding('Be more specific');
      await _waitFor(
        session.container,
        (s) =>
            s.phase == AgentSessionPhase.awaitingUnderstanding &&
            s.proposal != null &&
            s.proposal != first,
      );

      expect(engine.prompts, hasLength(2));
      notifier.approveUnderstanding();
      await future;

      expect(
        session.container.read(agentTaskSessionProvider).phase,
        AgentSessionPhase.completed,
      );
    },
  );

  test('empty correction is ignored while awaiting understanding', () async {
    final engine = _ScriptedEngine([
      (_) => _emit(_understanding()),
      (_) => _emit(_finalAnswer),
    ]);
    final session = buildSession(engine);
    final notifier = session.notifier;

    final future = notifier.submit('Do it');
    await _waitFor(
      session.container,
      (s) => s.phase == AgentSessionPhase.awaitingUnderstanding,
    );

    notifier.correctUnderstanding('   ');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(
      session.container.read(agentTaskSessionProvider).phase,
      AgentSessionPhase.awaitingUnderstanding,
    );
    expect(engine.prompts, hasLength(1));

    notifier.approveUnderstanding();
    await future;
  });

  test('only proposed tools can be selected', () async {
    final engine = _ScriptedEngine([
      (_) => _emit(_understanding(tools: ['create_file'])),
      (_) => _emit(_finalAnswer),
    ]);
    final session = buildSession(engine);
    final notifier = session.notifier;

    final future = notifier.submit('Do it');
    await _waitFor(
      session.container,
      (s) => s.phase == AgentSessionPhase.awaitingUnderstanding,
    );

    notifier.toggleToolSelection('not_proposed', true);
    expect(
      session.container.read(agentTaskSessionProvider).selectedTools,
      isEmpty,
    );

    notifier.toggleToolSelection('create_file', true);
    expect(session.container.read(agentTaskSessionProvider).selectedTools, {
      'create_file',
    });

    notifier.approveUnderstanding();
    await future;

    expect(
      session.container.read(agentTaskSessionProvider).selectedTools,
      isEmpty,
    );
  });

  test(
    'autonomous mode uses selected tools without a per-call prompt',
    () async {
      await settingsRepository.setPermissionPromptMode(
        PermissionPromptMode.neverAsk,
      );
      final engine = _ScriptedEngine([
        (_) => _emit(_understanding(tools: ['create_file'])),
        (_) =>
            _emit(_toolCall('create_file', {'path': 'a.txt', 'content': 'hi'})),
        (_) => _emit(_finalAnswer),
      ]);
      final session = buildSession(engine);
      final notifier = session.notifier;

      final future = notifier.submit('Create a.txt');
      await _waitFor(
        session.container,
        (s) => s.phase == AgentSessionPhase.awaitingUnderstanding,
      );
      notifier.toggleToolSelection('create_file', true);
      notifier.approveUnderstanding();
      await future;

      final state = session.container.read(agentTaskSessionProvider);
      expect(state.phase, AgentSessionPhase.completed);
      expect(await workspace.fileSystem.exists('a.txt'), isTrue);
      expect(state.toolCalls, hasLength(1));
      expect(state.toolCalls.single.approvalState, isNot(ApprovalState.denied));
      expect(
        state.events.where(
          (e) => e.eventType == AgentEventType.permissionRequested,
        ),
        isEmpty,
      );
    },
  );

  test('allow once approves a single destructive call', () async {
    final engine = _ScriptedEngine([
      (_) => _emit(_understanding(tools: ['create_file'])),
      (_) =>
          _emit(_toolCall('create_file', {'path': 'a.txt', 'content': 'hi'})),
      (_) => _emit(_finalAnswer),
    ]);
    final session = buildSession(engine);
    final notifier = session.notifier;

    final future = notifier.submit('Create a.txt');
    await _waitFor(
      session.container,
      (s) => s.phase == AgentSessionPhase.awaitingUnderstanding,
    );
    notifier.approveUnderstanding();
    await _waitFor(
      session.container,
      (s) => s.phase == AgentSessionPhase.awaitingPermission,
    );

    final request = session.container
        .read(agentTaskSessionProvider)
        .permissionRequest;
    expect(request, isNotNull);
    expect(request!.risk, ToolRisk.destructive);

    notifier.resolvePermission(ToolPermissionGrant.allowOnce);
    await future;

    final state = session.container.read(agentTaskSessionProvider);
    expect(state.phase, AgentSessionPhase.completed);
    expect(await workspace.fileSystem.exists('a.txt'), isTrue);
    expect(state.toolCalls.single.approvalState, ApprovalState.approved);
    expect(
      state.events.map((e) => e.eventType),
      contains(AgentEventType.permissionResolved),
    );
  });

  test(
    'allow for task caches destructive approval for the rest of the task',
    () async {
      final engine = _ScriptedEngine([
        (_) => _emit(_understanding(tools: ['create_file'])),
        (_) =>
            _emit(_toolCall('create_file', {'path': 'a.txt', 'content': '1'})),
        (_) =>
            _emit(_toolCall('create_file', {'path': 'b.txt', 'content': '2'})),
        (_) => _emit(_finalAnswer),
      ]);
      final session = buildSession(engine);
      final notifier = session.notifier;

      final future = notifier.submit('Create two files');
      await _waitFor(
        session.container,
        (s) => s.phase == AgentSessionPhase.awaitingUnderstanding,
      );
      notifier.approveUnderstanding();
      await _waitFor(
        session.container,
        (s) => s.phase == AgentSessionPhase.awaitingPermission,
      );

      notifier.resolvePermission(ToolPermissionGrant.allowForTask);
      await future;

      expect(await workspace.fileSystem.exists('a.txt'), isTrue);
      expect(await workspace.fileSystem.exists('b.txt'), isTrue);
      final state = session.container.read(agentTaskSessionProvider);
      final requested = state.events.where(
        (e) => e.eventType == AgentEventType.permissionRequested,
      );
      expect(requested, hasLength(1));
    },
  );

  test('deny prevents the tool from running', () async {
    final engine = _ScriptedEngine([
      (_) => _emit(_understanding(tools: ['create_file'])),
      (_) =>
          _emit(_toolCall('create_file', {'path': 'a.txt', 'content': 'hi'})),
      (_) => _emit(_finalAnswer),
    ]);
    final session = buildSession(engine);
    final notifier = session.notifier;

    final future = notifier.submit('Create a.txt');
    await _waitFor(
      session.container,
      (s) => s.phase == AgentSessionPhase.awaitingUnderstanding,
    );
    notifier.approveUnderstanding();
    await _waitFor(
      session.container,
      (s) => s.phase == AgentSessionPhase.awaitingPermission,
    );

    notifier.resolvePermission(ToolPermissionGrant.deny);
    await future;

    expect(await workspace.fileSystem.exists('a.txt'), isFalse);
    final state = session.container.read(agentTaskSessionProvider);
    expect(state.toolCalls.single.approvalState, ApprovalState.denied);
  });

  test(
    'cancel while waiting for permission ends the task as cancelled',
    () async {
      final engine = _ScriptedEngine([
        (_) => _emit(_understanding(tools: ['create_file'])),
        (_) =>
            _emit(_toolCall('create_file', {'path': 'a.txt', 'content': 'hi'})),
        (_) => _emit(_finalAnswer),
      ]);
      final session = buildSession(engine);
      final notifier = session.notifier;

      final future = notifier.submit('Create a.txt');
      await _waitFor(
        session.container,
        (s) => s.phase == AgentSessionPhase.awaitingUnderstanding,
      );
      notifier.approveUnderstanding();
      await _waitFor(
        session.container,
        (s) => s.phase == AgentSessionPhase.awaitingPermission,
      );

      await notifier.cancel();
      await future;

      expect(
        session.container.read(agentTaskSessionProvider).phase,
        AgentSessionPhase.cancelled,
      );
      expect(await workspace.fileSystem.exists('a.txt'), isFalse);
    },
  );

  test('a second submit is ignored while a task is active', () async {
    final engine = _ScriptedEngine([
      (_) => _emit(_understanding()),
      (_) => _emit(_finalAnswer),
    ]);
    final session = buildSession(engine);
    final notifier = session.notifier;

    final future = notifier.submit('First task');
    await _waitFor(
      session.container,
      (s) => s.phase == AgentSessionPhase.awaitingUnderstanding,
    );

    await notifier.submit('Second task');

    expect(engine.prompts, hasLength(1));
    expect(
      session.container.read(agentTaskSessionProvider).userRequest,
      'First task',
    );

    notifier.approveUnderstanding();
    await future;
  });

  test('completed result sets the final task status', () async {
    final engine = _ScriptedEngine([
      (_) => _emit(_understanding()),
      (_) => _emit(_finalAnswer),
    ]);
    final session = buildSession(engine);
    final notifier = session.notifier;

    final future = notifier.submit('Do it');
    await _waitFor(
      session.container,
      (s) => s.phase == AgentSessionPhase.awaitingUnderstanding,
    );
    notifier.approveUnderstanding();
    await future;

    final state = session.container.read(agentTaskSessionProvider);
    expect(state.phase, AgentSessionPhase.completed);
    expect(state.taskStatus, AgentTaskStatus.completed);
  });

  test('failed result sets the final task status', () async {
    final engine = _ScriptedEngine([
      (_) => _emit(_understanding()),
      (_) => Stream<String>.error(StateError('model exploded')),
    ]);
    final session = buildSession(engine);
    final notifier = session.notifier;

    final future = notifier.submit('Do it');
    await _waitFor(
      session.container,
      (s) => s.phase == AgentSessionPhase.awaitingUnderstanding,
    );
    notifier.approveUnderstanding();
    await future;

    final state = session.container.read(agentTaskSessionProvider);
    expect(state.phase, AgentSessionPhase.failed);
    expect(state.taskStatus, AgentTaskStatus.failed);
  });

  test('cancelled result sets the final task status', () async {
    final engine = _ScriptedEngine([
      (_) => _emit(_understanding()),
      (_) => _emit(_finalAnswer),
    ]);
    final session = buildSession(engine);
    final notifier = session.notifier;

    final future = notifier.submit('Do it');
    await _waitFor(
      session.container,
      (s) => s.phase == AgentSessionPhase.awaitingUnderstanding,
    );
    await notifier.cancel();
    await future;

    final state = session.container.read(agentTaskSessionProvider);
    expect(state.phase, AgentSessionPhase.cancelled);
    expect(state.taskStatus, AgentTaskStatus.cancelled);
  });

  test('late approval after terminal cancellation is ignored', () async {
    final engine = _ScriptedEngine([
      (_) => _emit(_understanding()),
      (_) => _emit(_finalAnswer),
    ]);
    final session = buildSession(engine);
    final notifier = session.notifier;

    final future = notifier.submit('Do it');
    await _waitFor(
      session.container,
      (s) => s.phase == AgentSessionPhase.awaitingUnderstanding,
    );
    await notifier.cancel();
    await future;

    notifier.approveUnderstanding();

    final state = session.container.read(agentTaskSessionProvider);
    expect(state.phase, AgentSessionPhase.cancelled);
    expect(state.proposal, isNull);
    expect(engine.prompts, hasLength(1));
  });

  test(
    'late permission response after terminal cancellation is ignored',
    () async {
      final engine = _ScriptedEngine([
        (_) => _emit(_understanding(tools: ['create_file'])),
        (_) =>
            _emit(_toolCall('create_file', {'path': 'a.txt', 'content': 'hi'})),
        (_) => _emit(_finalAnswer),
      ]);
      final session = buildSession(engine);
      final notifier = session.notifier;

      final future = notifier.submit('Create a.txt');
      await _waitFor(
        session.container,
        (s) => s.phase == AgentSessionPhase.awaitingUnderstanding,
      );
      notifier.approveUnderstanding();
      await _waitFor(
        session.container,
        (s) => s.phase == AgentSessionPhase.awaitingPermission,
      );
      await notifier.cancel();
      await future;

      notifier.resolvePermission(ToolPermissionGrant.allowOnce);

      final state = session.container.read(agentTaskSessionProvider);
      expect(state.phase, AgentSessionPhase.cancelled);
      expect(state.permissionRequest, isNull);
      expect(await workspace.fileSystem.exists('a.txt'), isFalse);
    },
  );

  test('progress subscriptions stop after the task completes', () async {
    final engine = _ScriptedEngine([
      (_) => _emit(_understanding()),
      (_) => _emit(_finalAnswer),
    ]);
    final session = buildSession(engine);
    final notifier = session.notifier;

    final future = notifier.submit('Do it');
    await _waitFor(
      session.container,
      (s) => s.phase == AgentSessionPhase.awaitingUnderstanding,
    );
    notifier.approveUnderstanding();
    await future;

    final completed = session.container.read(agentTaskSessionProvider);
    expect(completed.events, isNotEmpty);
    final eventCount = completed.events.length;

    await database.agentEventDao.insertEvent(
      AgentEventsCompanion.insert(
        id: 'late-event',
        taskId: completed.taskId!,
        sequence: 999,
        eventType: AgentEventType.taskCompleted,
        description: 'late event',
        status: const Value(AgentEventStatus.success),
        startedAt: DateTime.now(),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final after = session.container.read(agentTaskSessionProvider);
    expect(after.events, hasLength(eventCount));
    expect(after.taskStatus, AgentTaskStatus.completed);
  });

  test('a later task subscribes after the previous task completed', () async {
    final engine = _ScriptedEngine([
      (_) => _emit(_understanding(text: 'First task')),
      (_) => _emit(_finalAnswer),
      (_) => _emit(_understanding(text: 'Second task')),
      (_) => _emit(_finalAnswer),
    ]);
    final session = buildSession(engine);
    final notifier = session.notifier;

    final firstFuture = notifier.submit('First');
    await _waitFor(
      session.container,
      (s) => s.phase == AgentSessionPhase.awaitingUnderstanding,
    );
    notifier.approveUnderstanding();
    await firstFuture;
    final firstTaskId = session.container.read(agentTaskSessionProvider).taskId;

    final secondFuture = notifier.submit('Second');
    await _waitFor(
      session.container,
      (s) => s.phase == AgentSessionPhase.awaitingUnderstanding,
    );
    notifier.approveUnderstanding();
    await secondFuture;

    final state = session.container.read(agentTaskSessionProvider);
    expect(state.phase, AgentSessionPhase.completed);
    expect(state.taskId, isNot(firstTaskId));
    expect(state.events, isNotEmpty);
    expect(state.taskStatus, AgentTaskStatus.completed);
  });

  test('stale updates from a previous task are ignored', () async {
    final engine = _ScriptedEngine([
      (_) => _emit(_understanding(text: 'Task A')),
      (_) => _emit(_finalAnswer),
      (_) => _emit(_understanding(text: 'Task B')),
    ]);
    final session = buildControlledSession(engine);
    final notifier = session.notifier;

    final firstFuture = notifier.submit('First task');
    await _awaitState(
      session.container,
      (s) => s.phase == AgentSessionPhase.awaitingUnderstanding,
    );
    notifier.approveUnderstanding();
    await firstFuture;
    final firstTaskId = session.container.read(agentTaskSessionProvider).taskId;
    expect(firstTaskId, isNotNull);

    await database.agentToolCallDao.insertToolCall(
      AgentToolCallsCompanion.insert(
        id: 'stale-call',
        taskId: firstTaskId!,
        toolName: 'read_file',
        argumentsJson: '{}',
        startedAt: DateTime.now(),
      ),
    );

    final secondFuture = notifier.submit('Second task');
    await _awaitState(
      session.container,
      (s) =>
          s.phase == AgentSessionPhase.awaitingUnderstanding &&
          s.taskId != firstTaskId,
    );
    final secondTaskId = session.container
        .read(agentTaskSessionProvider)
        .taskId!;

    // Sync the controlled streams with Task B's real persisted state.
    session.streams.emitTask(
      await database.agentTaskDao.findById(secondTaskId),
    );
    session.streams.emitEvents(
      await database.agentEventDao.getForTask(secondTaskId),
    );
    session.streams.emitToolCalls(
      await database.agentToolCallDao.getForTask(secondTaskId),
    );

    final baseline = session.container.read(agentTaskSessionProvider);
    expect(baseline.taskStatus, AgentTaskStatus.queued);

    // Deliver Task A's data through Task B's still-open subscriptions.
    session.streams.emitTask(await database.agentTaskDao.findById(firstTaskId));
    session.streams.emitEvents(
      await database.agentEventDao.getForTask(firstTaskId),
    );
    session.streams.emitToolCalls(
      await database.agentToolCallDao.getForTask(firstTaskId),
    );

    final afterStale = session.container.read(agentTaskSessionProvider);
    expect(afterStale.taskStatus, AgentTaskStatus.queued);
    expect(
      afterStale.events.map((event) => event.id),
      baseline.events.map((event) => event.id),
    );
    expect(afterStale.toolCalls, isEmpty);

    // Legitimate Task B updates must still be accepted.
    final marked = await session.streams.taskRepository.markWaitingPermission(
      secondTaskId,
      onlyIfActive: true,
    );
    expect(marked, isTrue);
    session.streams.emitTask(
      await database.agentTaskDao.findById(secondTaskId),
    );

    await database.agentEventDao.insertEvent(
      AgentEventsCompanion.insert(
        id: 'b-event-accepted',
        taskId: secondTaskId,
        sequence: 999,
        eventType: AgentEventType.toolStarted,
        description: 'Task B event',
        startedAt: DateTime.now(),
      ),
    );
    session.streams.emitEvents(
      await database.agentEventDao.getForTask(secondTaskId),
    );

    await database.agentToolCallDao.insertToolCall(
      AgentToolCallsCompanion.insert(
        id: 'b-call-accepted',
        taskId: secondTaskId,
        toolName: 'read_file',
        argumentsJson: '{}',
        startedAt: DateTime.now(),
      ),
    );
    session.streams.emitToolCalls(
      await database.agentToolCallDao.getForTask(secondTaskId),
    );

    final afterLegit = session.container.read(agentTaskSessionProvider);
    expect(afterLegit.taskStatus, AgentTaskStatus.waitingPermission);
    expect(
      afterLegit.events.map((event) => event.id),
      contains('b-event-accepted'),
    );
    expect(
      afterLegit.toolCalls.map((call) => call.id),
      contains('b-call-accepted'),
    );

    await notifier.cancel();
    await secondFuture;
    expect(
      session.container.read(agentTaskSessionProvider).phase,
      AgentSessionPhase.cancelled,
    );
  });

  testWidgets('navigating away from the task page does not cancel the task', (
    tester,
  ) async {
    final engine = _ScriptedEngine([
      (_) => _emit(_understanding()),
      (_) => _emit(_finalAnswer),
    ]);
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        inferenceEngineProvider.overrideWithValue(engine),
        agentWorkspaceProvider.overrideWith((ref) async => workspace),
      ],
    );
    addTearDown(container.dispose);

    Widget page() => UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: AgentTaskPage()),
    );

    await tester.pumpWidget(page());
    final notifier = container.read(agentTaskSessionProvider.notifier);
    unawaited(notifier.submit('Do it'));
    await _pumpUntil(
      tester,
      () =>
          container.read(agentTaskSessionProvider).phase ==
          AgentSessionPhase.awaitingUnderstanding,
    );
    expect(find.text('Do the task'), findsOneWidget);

    // Navigate away, disposing the page widget but not the session provider.
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('elsewhere'))),
    );
    await tester.pumpAndSettle();
    expect(engine.cancelCalled, isFalse);
    expect(
      container.read(agentTaskSessionProvider).phase,
      AgentSessionPhase.awaitingUnderstanding,
    );

    // Returning shows the still-pending review.
    await tester.pumpWidget(page());
    await tester.pump();
    expect(find.text('Do the task'), findsOneWidget);

    unawaited(notifier.cancel());
    await _pumpUntil(
      tester,
      () =>
          container.read(agentTaskSessionProvider).phase ==
          AgentSessionPhase.cancelled,
    );
    // Flush drift's zero-duration stream-close timer before teardown.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
  });
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() predicate, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    if (predicate()) return;
    await tester.pump(const Duration(milliseconds: 10));
  }
  fail('Timed out waiting for the widget condition.');
}
