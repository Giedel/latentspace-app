import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_runner.dart';
import 'package:latentspace/core/ai/agent/agent_runner_models.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/notes/create_note_tool.dart';
import 'package:latentspace/core/ai/agent/tools/notes/delete_note_tool.dart';
import 'package:latentspace/core/ai/agent/tools/notes/update_note_tool.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';
import 'package:latentspace/core/ai/agent/tools/tool_outcome.dart';
import 'package:latentspace/core/ai/agent/tools/tool_registry_factory.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_engine.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/daos/agent_tool_call_dao.dart';
import 'package:latentspace/core/database/repositories/agent_event_repository.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';
import 'package:latentspace/core/filesystem/sandbox_file_system.dart';
import 'package:latentspace/core/filesystem/temp_directory_file_system.dart';
import 'package:latentspace/core/notes/notes_service.dart';

import '../../../helpers/domain_tool_test_doubles.dart';
import '../../../helpers/test_database.dart';

/// Minimal scripted inference engine for one agent task.
///
/// Responses are queued in the exact order the agent asks for them:
/// understanding first, then one entry per execution step.
class ScriptedInferenceEngine implements InferenceEngine {
  final List<Stream<String> Function(String prompt)> _handlers = [];
  final List<String> prompts = [];
  int _index = 0;
  bool cancelCalled = false;

  void enqueueText(String text) {
    _handlers.add((_) => Stream.value(text));
  }

  void enqueueUnderstanding({
    String understanding = 'Run the domain tool',
    List<String> proposedActions = const ['Use the domain tool'],
  }) {
    enqueueText(
      jsonEncode({
        'understanding': understanding,
        'proposed_actions': proposedActions,
      }),
    );
  }

  void enqueueToolCall(
    String tool, {
    Map<String, Object?> arguments = const {},
  }) {
    enqueueText(
      jsonEncode({'type': 'tool_call', 'tool': tool, 'arguments': arguments}),
    );
  }

  void enqueueFinalAnswer([String answer = 'Done']) {
    enqueueText(jsonEncode({'type': 'final_answer', 'answer': answer}));
  }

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

/// Wires a real [AgentRunner] around one [FakeDomainTool] and an in-memory
/// database, with an explicitly chosen permission mode.
///
/// Nothing in the permission or audit path is mocked: the harness only supplies
/// the scripted model, the domain tool, and the callbacks a UI would provide.
class DomainHarness {
  DomainHarness._({
    required this.database,
    required this.engine,
    required this.runner,
    required this.tool,
    required this.service,
    required this.taskRepository,
    required this.eventRepository,
  });

  final AppDatabase database;
  final ScriptedInferenceEngine engine;
  final AgentRunner runner;
  final FakeDomainTool tool;
  final FakeDomainService service;
  final AgentTaskRepository taskRepository;
  final AgentEventRepository eventRepository;

  /// Every permission prompt the runner asked for, in order.
  final List<ToolPermissionRequest> permissionRequests = [];

  static Future<DomainHarness> create({
    String risk = ToolRisk.safe,
    String permissionMode = PermissionPromptMode.askDestructive,
    ToolAvailability availability = const ToolAvailability(),
    Object? executionError,
    Object? storeError,
    Future<void> Function()? beforeExecute,
    Future<void> Function()? beforeStore,
    int maxSteps = 10,
    AppDatabase? database,
    AgentToolCallDao? toolCallDao,
  }) async {
    final resolvedDatabase = database ?? createTestDatabase();
    final service = FakeDomainService(
      storeError: storeError,
      beforeStore: beforeStore,
    );
    final tool = FakeDomainTool(
      service,
      risk: risk,
      availability: availability,
      executionError: executionError,
      beforeExecute: beforeExecute,
    );
    final registry = createAgentToolRegistry(domainTools: [tool]);
    final settingsRepository = SettingsRepository(resolvedDatabase.settingsDao);
    await settingsRepository.setPermissionPromptMode(permissionMode);

    final engine = ScriptedInferenceEngine();
    final taskRepository = AgentTaskRepository(resolvedDatabase.agentTaskDao);
    final eventRepository = AgentEventRepository(
      resolvedDatabase.agentEventDao,
    );
    final runner = AgentRunner(
      inferenceEngine: engine,
      toolRegistry: registry,
      taskRepository: taskRepository,
      eventRepository: eventRepository,
      toolCallDao: toolCallDao ?? resolvedDatabase.agentToolCallDao,
      settingsRepository: settingsRepository,
      maxSteps: maxSteps,
    );

    return DomainHarness._(
      database: resolvedDatabase,
      engine: engine,
      runner: runner,
      tool: tool,
      service: service,
      taskRepository: taskRepository,
      eventRepository: eventRepository,
    );
  }

  Future<void> close() => database.close();

  /// Runs one task. Queue the model responses on [engine] first.
  Future<AgentRunResult> run({
    String userRequest = 'Run the domain tool',
    SandboxFileSystem? fileSystem,
    Future<bool> Function(ToolPermissionRequest)? onPermissionRequest,
    Future<ToolPermissionGrant> Function(ToolPermissionRequest)?
    onPermissionDecision,
  }) {
    return runner.runTask(
      userRequest: userRequest,
      fileSystem: fileSystem,
      onUnderstandingConfirmation: (_) async =>
          const UnderstandingDecision.approve(),
      onPermissionRequest: onPermissionRequest == null
          ? null
          : (request) {
              permissionRequests.add(request);
              return onPermissionRequest(request);
            },
      onPermissionDecision: onPermissionDecision == null
          ? null
          : (request) {
              permissionRequests.add(request);
              return onPermissionDecision(request);
            },
    );
  }

  Future<List<AgentToolCall>> toolCalls(String taskId) =>
      database.agentToolCallDao.getForTask(taskId);

  Future<List<AgentEvent>> events(String taskId) =>
      eventRepository.getForTask(taskId);

  Future<AgentTask?> task(String taskId) => taskRepository.findById(taskId);
}

/// Tool-call DAO that runs [onApproved] right after an approval is persisted.
///
/// This is the test seam for "cancelled after approval but before execution":
/// the runner has already written `approved`, but has not called the tool yet.
class _CancellingApprovalToolCallDao extends AgentToolCallDao {
  _CancellingApprovalToolCallDao(super.db, {required this.onApproved});

  final Future<void> Function() onApproved;
  bool _triggered = false;

  @override
  Future<int> setApprovalState(String id, String approvalState) async {
    final rows = await super.setApprovalState(id, approvalState);
    if (!_triggered && approvalState == ApprovalState.approved) {
      _triggered = true;
      await onApproved();
    }
    return rows;
  }
}

/// Asserts the persisted audit fields of one tool call.
///
/// Optional arguments are only checked when provided. Pass [checkResultJson]
/// or [checkErrorDetails] to assert a field even when the expected value is
/// null.
void expectToolCall(
  AgentToolCall call, {
  required String toolName,
  String? risk,
  String? approvalState,
  String? argumentsJson,
  String? resultJson,
  String? errorDetails,
  bool checkResultJson = false,
  bool checkErrorDetails = false,
  bool completed = true,
}) {
  expect(call.toolName, toolName);
  if (risk != null) expect(call.riskLevel, risk);
  if (approvalState != null) expect(call.approvalState, approvalState);
  if (argumentsJson != null) expect(call.argumentsJson, argumentsJson);
  if (checkResultJson || resultJson != null) {
    expect(call.resultJson, resultJson);
  }
  if (checkErrorDetails || errorDetails != null) {
    expect(call.errorDetails, errorDetails);
  }
  if (completed) expect(call.completedAt, isNotNull);
}

/// Asserts the exact event type order.
void expectEventTypes(List<AgentEvent> events, List<String> expected) {
  expect(events.map((event) => event.eventType).toList(), expected);
}

/// Asserts that event sequence numbers are strictly increasing.
void expectSequencesMonotonic(List<AgentEvent> events) {
  for (var i = 1; i < events.length; i++) {
    expect(
      events[i].sequence,
      greaterThan(events[i - 1].sequence),
      reason: 'event sequence must increase at index $i',
    );
  }
}

/// Reads every tool observation embedded in [prompt].
List<Map<String, Object?>> observationsFromPrompt(String prompt) {
  final matches = RegExp(r'Step \d+: (\{.*\})').allMatches(prompt);
  return [
    for (final match in matches)
      jsonDecode(match.group(1)!) as Map<String, Object?>,
  ];
}

/// Reads every tool observation embedded in the most recent prompt.
List<Map<String, Object?>> allObservations(DomainHarness harness) =>
    observationsFromPrompt(harness.engine.prompts.last);

/// Reads the last tool observation embedded in [prompt].
Map<String, Object?> lastObservationFromPrompt(String prompt) {
  final observations = observationsFromPrompt(prompt);
  expect(observations, isNotEmpty, reason: 'no tool observation in the prompt');
  return observations.last;
}

/// Reads the last tool observation embedded in the most recent prompt.
Map<String, Object?> lastObservation(DomainHarness harness) =>
    lastObservationFromPrompt(harness.engine.prompts.last);

/// Asserts the model-facing observation shape.
void expectObservation(
  Map<String, Object?> observation, {
  required bool isError,
  Map<String, Object?>? output,
  String? errorCode,
}) {
  expect(observation['is_error'], isError);
  final rawOutput = observation['output'];
  expect(rawOutput, isA<Map<String, Object?>>());
  final observed = rawOutput as Map<String, Object?>;
  if (output != null) expect(observed, output);
  if (errorCode != null) {
    expect(observed['error_code'], errorCode);
    expect(observed.keys.toSet(), {'error', 'error_code'});
  }
}

/// Asserts that none of the forbidden internal details leaked into [text].
void expectNoRawDetails(String text, Iterable<String> forbidden) {
  for (final value in forbidden) {
    expect(text, isNot(contains(value)), reason: 'leaked "$value"');
  }
}

const _domainToolName = 'fake_domain_write';
const _domainArguments = <String, Object?>{'value': 'hello'};
const _twoCalls = <Map<String, Object?>>[
  {'value': 'first'},
  {'value': 'second'},
];
const _riskLevels = [
  ToolRisk.safe,
  ToolRisk.destructive,
  ToolRisk.sensitive,
  ToolRisk.external,
];

typedef _DomainScenario = ({DomainHarness harness, AgentRunResult result});

/// Unexpected exception type used to prove the runner normalizes it safely.
class _UnexpectedDomainException implements Exception {
  _UnexpectedDomainException(this.message);

  final String message;

  @override
  String toString() => '_UnexpectedDomainException: $message';
}

/// Runs one tool call through the real agent flow and returns the persisted
/// harness plus the task result.
Future<_DomainScenario> _runDomainTool({
  required String mode,
  required String risk,
  required bool approve,
  List<Map<String, Object?>> calls = const [_domainArguments],
  Future<ToolPermissionGrant> Function(ToolPermissionRequest)?
  onPermissionDecision,
  Object? executionError,
  Object? storeError,
}) async {
  final harness = await DomainHarness.create(
    risk: risk,
    permissionMode: mode,
    executionError: executionError,
    storeError: storeError,
  );
  addTearDown(harness.close);
  harness.engine.enqueueUnderstanding();
  for (final arguments in calls) {
    harness.engine.enqueueToolCall(_domainToolName, arguments: arguments);
  }
  harness.engine.enqueueFinalAnswer();
  final result = await harness.run(
    onPermissionRequest: onPermissionDecision == null
        ? (_) async => approve
        : null,
    onPermissionDecision: onPermissionDecision,
  );
  return (harness: harness, result: result);
}

/// Asserts an executed domain call and its full audit trail.
///
/// [prompts] is the number of permission prompts the mode should have shown.
Future<void> _expectExecuted(
  _DomainScenario scenario, {
  required int prompts,
}) async {
  final harness = scenario.harness;
  expect(scenario.result.status, AgentTaskStatus.completed);
  expect(harness.service.calls, 1);
  expect(harness.permissionRequests, hasLength(prompts));
  for (final request in harness.permissionRequests) {
    expect(request.toolName, _domainToolName);
    expect(request.risk, harness.tool.risk);
  }

  final call = (await harness.toolCalls(scenario.result.taskId)).single;
  expectToolCall(
    call,
    toolName: _domainToolName,
    risk: harness.tool.risk,
    approvalState: prompts == 0
        ? ApprovalState.notRequired
        : ApprovalState.approved,
    argumentsJson: jsonEncode(_domainArguments),
    resultJson: jsonEncode({'stored': 'stored:hello'}),
    checkErrorDetails: true,
  );

  final events = await harness.events(scenario.result.taskId);
  expectEventTypes(events, [
    AgentEventType.taskStarted,
    AgentEventType.toolStarted,
    if (prompts > 0) ...[
      AgentEventType.permissionRequested,
      AgentEventType.permissionResolved,
    ],
    AgentEventType.toolFinished,
    AgentEventType.taskCompleted,
  ]);
  expectSequencesMonotonic(events);
  expect(
    events
        .firstWhere((event) => event.eventType == AgentEventType.toolFinished)
        .status,
    AgentEventStatus.success,
  );

  expectObservation(
    lastObservationFromPrompt(harness.engine.prompts.last),
    isError: false,
    output: {'stored': 'stored:hello'},
  );
  expect(
    (await harness.task(scenario.result.taskId))?.status,
    AgentTaskStatus.completed,
  );
}

/// Asserts a call blocked by permission denial and its full audit trail.
Future<void> _expectBlocked(
  _DomainScenario scenario, {
  required bool prompted,
}) async {
  final harness = scenario.harness;
  expect(scenario.result.status, AgentTaskStatus.completed);
  expect(harness.service.calls, 0);
  expect(harness.permissionRequests, hasLength(prompted ? 1 : 0));

  final deniedAudit = jsonEncode({
    'status': 'error',
    'error_code': ToolErrorCode.permissionDenied,
    'message': 'Permission denied for "$_domainToolName".',
    'diagnostic': {'type': 'ToolPermissionException'},
  });
  final call = (await harness.toolCalls(scenario.result.taskId)).single;
  expectToolCall(
    call,
    toolName: _domainToolName,
    risk: harness.tool.risk,
    approvalState: ApprovalState.denied,
    argumentsJson: jsonEncode(_domainArguments),
    resultJson: deniedAudit,
    errorDetails: 'Permission was denied for "$_domainToolName".',
    checkResultJson: true,
    checkErrorDetails: true,
  );

  final events = await harness.events(scenario.result.taskId);
  expectEventTypes(events, [
    AgentEventType.taskStarted,
    AgentEventType.toolStarted,
    if (prompted) ...[
      AgentEventType.permissionRequested,
      AgentEventType.permissionResolved,
    ],
    AgentEventType.toolFinished,
    AgentEventType.taskCompleted,
  ]);
  expectSequencesMonotonic(events);
  final resolved = events.where(
    (event) => event.eventType == AgentEventType.permissionResolved,
  );
  expect(resolved, hasLength(prompted ? 1 : 0));
  if (prompted) expect(resolved.single.status, AgentEventStatus.failed);
  expect(
    events
        .firstWhere((event) => event.eventType == AgentEventType.toolFinished)
        .status,
    AgentEventStatus.failed,
  );

  expectObservation(
    lastObservationFromPrompt(harness.engine.prompts.last),
    isError: true,
    errorCode: ToolErrorCode.permissionDenied,
  );
  expectNoRawDetails(harness.engine.prompts.last, [
    'User denied the operation',
  ]);
  expect(
    (await harness.task(scenario.result.taskId))?.status,
    AgentTaskStatus.completed,
  );
}

/// Asserts two executed calls of the same tool and their combined audit trail.
///
/// [promptsPerCall] says how many permission prompts each call should show
/// (`[1, 0]` proves a cached approval, `[1, 1]` proves none).
Future<void> _expectRepeatedExecutions(
  _DomainScenario scenario, {
  required List<Map<String, Object?>> calls,
  required List<int> promptsPerCall,
}) async {
  final harness = scenario.harness;
  final promptCount = promptsPerCall.fold<int>(0, (sum, count) => sum + count);
  expect(scenario.result.status, AgentTaskStatus.completed);
  expect(harness.service.calls, calls.length);
  expect(harness.permissionRequests, hasLength(promptCount));
  for (final request in harness.permissionRequests) {
    expect(request.toolName, _domainToolName);
    expect(request.risk, harness.tool.risk);
  }

  final rows = await harness.toolCalls(scenario.result.taskId);
  expect(rows, hasLength(calls.length));
  expect(rows.map((row) => row.id).toSet(), hasLength(calls.length));
  for (var i = 0; i < rows.length; i++) {
    expectToolCall(
      rows[i],
      toolName: _domainToolName,
      risk: harness.tool.risk,
      approvalState: ApprovalState.approved,
      argumentsJson: jsonEncode(calls[i]),
      resultJson: jsonEncode({'stored': 'stored:${calls[i]['value']}'}),
      checkErrorDetails: true,
    );
  }

  final events = await harness.events(scenario.result.taskId);
  expectEventTypes(events, [
    AgentEventType.taskStarted,
    for (final prompts in promptsPerCall) ...[
      AgentEventType.toolStarted,
      if (prompts > 0) ...[
        AgentEventType.permissionRequested,
        AgentEventType.permissionResolved,
      ],
      AgentEventType.toolFinished,
    ],
    AgentEventType.taskCompleted,
  ]);
  expectSequencesMonotonic(events);
  expect(
    events.where((event) => event.eventType == AgentEventType.toolStarted),
    hasLength(calls.length),
  );
  final finished = events
      .where((event) => event.eventType == AgentEventType.toolFinished)
      .toList();
  expect(finished, hasLength(calls.length));
  expect(
    finished.map((event) => event.status),
    everyElement(AgentEventStatus.success),
  );

  final observations = allObservations(harness);
  expect(observations, hasLength(calls.length));
  for (var i = 0; i < observations.length; i++) {
    expectObservation(
      observations[i],
      isError: false,
      output: {'stored': 'stored:${calls[i]['value']}'},
    );
  }
  expect(
    (await harness.task(scenario.result.taskId))?.status,
    AgentTaskStatus.completed,
  );
}

/// Asserts an argument-validation failure and its full audit trail.
Future<void> _expectInvalidArguments(
  _DomainScenario scenario, {
  required Map<String, Object?> arguments,
}) async {
  final harness = scenario.harness;
  expect(scenario.result.status, AgentTaskStatus.completed);
  expect(scenario.result.finalAnswer, 'Done');
  expect(harness.service.calls, 0);
  expect(harness.tool.sawFileSystem, isNull);
  expect(harness.permissionRequests, isEmpty);

  final call = (await harness.toolCalls(scenario.result.taskId)).single;
  final audit = jsonEncode({
    'status': 'error',
    'error_code': ToolErrorCode.invalidArguments,
    'message':
        'Invalid arguments for "$_domainToolName". '
        'Check the tool schema and retry.',
    'diagnostic': {'type': 'ToolValidationException'},
  });
  expectToolCall(
    call,
    toolName: _domainToolName,
    risk: ToolRisk.safe,
    approvalState: ApprovalState.notRequired,
    argumentsJson: jsonEncode(arguments),
    resultJson: audit,
    errorDetails:
        '"$_domainToolName" could not run because its input was invalid.',
    checkResultJson: true,
    checkErrorDetails: true,
  );

  final events = await harness.events(scenario.result.taskId);
  expectEventTypes(events, [
    AgentEventType.taskStarted,
    AgentEventType.toolStarted,
    AgentEventType.toolFinished,
    AgentEventType.taskCompleted,
  ]);
  expectSequencesMonotonic(events);
  expect(
    events
        .firstWhere((event) => event.eventType == AgentEventType.toolFinished)
        .status,
    AgentEventStatus.failed,
  );

  expectObservation(
    lastObservationFromPrompt(harness.engine.prompts.last),
    isError: true,
    errorCode: ToolErrorCode.invalidArguments,
  );

  // Validator text is internal: it must not reach the model or the audit.
  final validatorDetails = [
    'arguments.value is required',
    'must be a string',
    'is not an allowed argument',
  ];
  expectNoRawDetails(harness.engine.prompts.last, validatorDetails);
  expectNoRawDetails(
    [
      call.resultJson ?? '',
      call.errorDetails ?? '',
      ...events.map((event) => event.description),
    ].join('\n'),
    validatorDetails,
  );

  expect(
    (await harness.task(scenario.result.taskId))?.status,
    AgentTaskStatus.completed,
  );
}

/// Asserts a normalized execution failure and its full audit trail.
///
/// [serviceCalls] distinguishes a failure inside the service from one thrown
/// before it was reached.
Future<void> _expectExecutionFailure(
  _DomainScenario scenario, {
  required int serviceCalls,
  required List<String> secrets,
}) async {
  final harness = scenario.harness;
  expect(scenario.result.status, AgentTaskStatus.completed);
  expect(scenario.result.finalAnswer, 'Done');
  expect(harness.service.calls, serviceCalls);
  expect(harness.tool.sawFileSystem, isFalse);
  expect(harness.permissionRequests, isEmpty);

  final call = (await harness.toolCalls(scenario.result.taskId)).single;
  final audit = jsonEncode({
    'status': 'error',
    'error_code': ToolErrorCode.executionFailed,
    'message': 'Tool "$_domainToolName" failed.',
    'diagnostic': {'type': 'ToolExecutionException'},
  });
  expectToolCall(
    call,
    toolName: _domainToolName,
    risk: ToolRisk.safe,
    approvalState: ApprovalState.notRequired,
    argumentsJson: jsonEncode(_domainArguments),
    resultJson: audit,
    errorDetails: '"$_domainToolName" could not complete.',
    checkResultJson: true,
    checkErrorDetails: true,
  );

  final events = await harness.events(scenario.result.taskId);
  expectEventTypes(events, [
    AgentEventType.taskStarted,
    AgentEventType.toolStarted,
    AgentEventType.toolFinished,
    AgentEventType.taskCompleted,
  ]);
  expectSequencesMonotonic(events);
  expect(
    events
        .firstWhere((event) => event.eventType == AgentEventType.toolFinished)
        .status,
    AgentEventStatus.failed,
  );

  expectObservation(
    lastObservationFromPrompt(harness.engine.prompts.last),
    isError: true,
    errorCode: ToolErrorCode.executionFailed,
  );

  final task = await harness.task(scenario.result.taskId);
  expect(task?.status, AgentTaskStatus.completed);
  expectNoRawDetails(harness.engine.prompts.last, secrets);
  expectNoRawDetails(
    [
      call.resultJson ?? '',
      call.errorDetails ?? '',
      task?.errorDetails ?? '',
      ...events.map((event) => event.description),
    ].join('\n'),
    secrets,
  );
}

/// Asserts cancellation while a tool is running.
///
/// The running call is allowed to finish and is audited normally; cancellation
/// is a control path after the step, not a rollback of started work.
Future<void> _expectCancelledDuringExecution(_DomainScenario scenario) async {
  final harness = scenario.harness;
  expect(scenario.result.status, AgentTaskStatus.cancelled);
  expect(scenario.result.finalAnswer, isNull);
  expect(harness.service.calls, 1);
  expect(harness.permissionRequests, isEmpty);

  final call = (await harness.toolCalls(scenario.result.taskId)).single;
  expectToolCall(
    call,
    toolName: _domainToolName,
    risk: ToolRisk.safe,
    approvalState: ApprovalState.notRequired,
    argumentsJson: jsonEncode(_domainArguments),
    resultJson: jsonEncode({'stored': 'stored:hello'}),
    checkErrorDetails: true,
  );

  final events = await harness.events(scenario.result.taskId);
  expectEventTypes(events, [
    AgentEventType.taskStarted,
    AgentEventType.toolStarted,
    AgentEventType.toolFinished,
    AgentEventType.taskCancelled,
  ]);
  expectSequencesMonotonic(events);
  expect(
    events
        .firstWhere((event) => event.eventType == AgentEventType.toolFinished)
        .status,
    AgentEventStatus.success,
  );
  expect(
    events
        .firstWhere((event) => event.eventType == AgentEventType.taskCancelled)
        .status,
    AgentEventStatus.cancelled,
  );

  final task = await harness.task(scenario.result.taskId);
  expect(task?.status, AgentTaskStatus.cancelled);
  expect(task?.errorDetails, isNull);

  // No model turn follows the cancelled step.
  expect(harness.engine.prompts, hasLength(2));
}

void main() {
  test('harness runs a safe domain tool end to end', () async {
    final harness = await DomainHarness.create();
    addTearDown(harness.close);
    harness.engine
      ..enqueueUnderstanding()
      ..enqueueToolCall('fake_domain_write', arguments: {'value': 'hello'})
      ..enqueueFinalAnswer();

    final result = await harness.run();

    expect(result.status, AgentTaskStatus.completed);
    expect(harness.service.calls, 1);
    expect(harness.service.lastValue, 'hello');
    expect(harness.tool.sawFileSystem, isFalse);
    expect(harness.permissionRequests, isEmpty);

    final calls = await harness.toolCalls(result.taskId);
    expect(calls, hasLength(1));
    expectToolCall(
      calls.single,
      toolName: 'fake_domain_write',
      risk: ToolRisk.safe,
      approvalState: ApprovalState.notRequired,
      argumentsJson: jsonEncode({'value': 'hello'}),
      resultJson: jsonEncode({'stored': 'stored:hello'}),
    );

    final events = await harness.events(result.taskId);
    expectEventTypes(events, [
      AgentEventType.taskStarted,
      AgentEventType.toolStarted,
      AgentEventType.toolFinished,
      AgentEventType.taskCompleted,
    ]);
    expectSequencesMonotonic(events);

    expectObservation(
      lastObservationFromPrompt(harness.engine.prompts.last),
      isError: false,
      output: {'stored': 'stored:hello'},
    );
  });

  test('expectToolCall can assert explicitly null audit fields', () {
    final call = AgentToolCall(
      id: 'call-1',
      taskId: 'task-1',
      attemptNumber: 1,
      toolName: 'fake_domain_write',
      argumentsJson: '{}',
      riskLevel: ToolRisk.safe,
      approvalState: ApprovalState.notRequired,
      startedAt: DateTime(2026, 12, 16),
    );

    expectToolCall(
      call,
      toolName: 'fake_domain_write',
      resultJson: null,
      errorDetails: null,
      checkResultJson: true,
      checkErrorDetails: true,
      completed: false,
    );
  });

  group('ask_every_time', () {
    for (final risk in _riskLevels) {
      test('ask_every_time prompts for $risk domain tools', () async {
        final scenario = await _runDomainTool(
          mode: PermissionPromptMode.askEveryTime,
          risk: risk,
          approve: true,
        );

        await _expectExecuted(scenario, prompts: 1);
      });

      test('ask_every_time denial blocks $risk domain tools', () async {
        final scenario = await _runDomainTool(
          mode: PermissionPromptMode.askEveryTime,
          risk: risk,
          approve: false,
        );

        await _expectBlocked(scenario, prompted: true);
      });
    }
  });

  group('ask_destructive', () {
    for (final risk in _riskLevels) {
      test('ask_destructive handles $risk domain tools', () async {
        final scenario = await _runDomainTool(
          mode: PermissionPromptMode.askDestructive,
          risk: risk,
          approve: true,
        );

        await _expectExecuted(scenario, prompts: risk == ToolRisk.safe ? 0 : 1);
      });
    }

    for (final risk in _riskLevels.where((risk) => risk != ToolRisk.safe)) {
      test('ask_destructive denial blocks $risk domain tools', () async {
        final scenario = await _runDomainTool(
          mode: PermissionPromptMode.askDestructive,
          risk: risk,
          approve: false,
        );

        await _expectBlocked(scenario, prompted: true);
      });
    }
  });

  group('never_ask', () {
    for (final risk in _riskLevels) {
      test('never_ask runs $risk domain tools without prompting', () async {
        final scenario = await _runDomainTool(
          mode: PermissionPromptMode.neverAsk,
          risk: risk,
          approve: true,
        );

        await _expectExecuted(scenario, prompts: 0);
      });
    }
  });

  group('approval caching', () {
    test(
      'ask_destructive reuses allowForTask for destructive domain tools',
      () async {
        final scenario = await _runDomainTool(
          mode: PermissionPromptMode.askDestructive,
          risk: ToolRisk.destructive,
          approve: true,
          calls: _twoCalls,
          onPermissionDecision: (_) async => ToolPermissionGrant.allowForTask,
        );

        await _expectRepeatedExecutions(
          scenario,
          calls: _twoCalls,
          promptsPerCall: const [1, 0],
        );
      },
    );

    test('ask_every_time never reuses allowForTask approval', () async {
      final scenario = await _runDomainTool(
        mode: PermissionPromptMode.askEveryTime,
        risk: ToolRisk.destructive,
        approve: true,
        calls: _twoCalls,
        onPermissionDecision: (_) async => ToolPermissionGrant.allowForTask,
      );

      await _expectRepeatedExecutions(
        scenario,
        calls: _twoCalls,
        promptsPerCall: const [1, 1],
      );
    });

    test(
      'ask_destructive does not cache allowForTask for sensitive domain tools',
      () async {
        final scenario = await _runDomainTool(
          mode: PermissionPromptMode.askDestructive,
          risk: ToolRisk.sensitive,
          approve: true,
          calls: _twoCalls,
          onPermissionDecision: (_) async => ToolPermissionGrant.allowForTask,
        );

        await _expectRepeatedExecutions(
          scenario,
          calls: _twoCalls,
          promptsPerCall: const [1, 1],
        );
      },
    );

    test(
      'ask_destructive does not cache allowForTask for external domain tools',
      () async {
        final scenario = await _runDomainTool(
          mode: PermissionPromptMode.askDestructive,
          risk: ToolRisk.external,
          approve: true,
          calls: _twoCalls,
          onPermissionDecision: (_) async => ToolPermissionGrant.allowForTask,
        );

        await _expectRepeatedExecutions(
          scenario,
          calls: _twoCalls,
          promptsPerCall: const [1, 1],
        );
      },
    );
  });

  group('permission control paths', () {
    test(
      'denying a domain permission decision returns a safe observation',
      () async {
        final scenario = await _runDomainTool(
          mode: PermissionPromptMode.askDestructive,
          risk: ToolRisk.destructive,
          approve: true,
          onPermissionDecision: (_) async => ToolPermissionGrant.deny,
        );

        await _expectBlocked(scenario, prompted: true);
      },
    );

    test('a failed permission request fails the domain task', () async {
      final harness = await DomainHarness.create(
        risk: ToolRisk.destructive,
        permissionMode: PermissionPromptMode.askDestructive,
      );
      addTearDown(harness.close);
      harness.engine
        ..enqueueUnderstanding()
        ..enqueueToolCall(_domainToolName, arguments: _domainArguments)
        ..enqueueFinalAnswer();

      final result = await harness.run(
        onPermissionRequest: (_) async =>
            throw StateError('RAW_SECRET permission UI crashed'),
      );

      expect(result.status, AgentTaskStatus.failed);
      expect(result.errorDetails, 'Permission request could not be completed');
      expect(harness.service.calls, 0);
      expect(harness.permissionRequests, hasLength(1));

      final call = (await harness.toolCalls(result.taskId)).single;
      expectToolCall(
        call,
        toolName: _domainToolName,
        risk: ToolRisk.destructive,
        approvalState: ApprovalState.denied,
        argumentsJson: jsonEncode(_domainArguments),
        resultJson: null,
        errorDetails: 'Permission request could not be completed',
        checkResultJson: true,
        checkErrorDetails: true,
      );

      final task = await harness.task(result.taskId);
      expect(task?.status, AgentTaskStatus.failed);
      expect(task?.errorDetails, 'Permission request could not be completed');

      final events = await harness.events(result.taskId);
      expectEventTypes(events, [
        AgentEventType.taskStarted,
        AgentEventType.toolStarted,
        AgentEventType.permissionRequested,
        AgentEventType.permissionResolved,
        AgentEventType.toolFinished,
        AgentEventType.taskFailed,
      ]);
      expectSequencesMonotonic(events);
      expect(
        events
            .firstWhere(
              (event) => event.eventType == AgentEventType.permissionResolved,
            )
            .status,
        AgentEventStatus.failed,
      );
      expect(
        events
            .firstWhere(
              (event) => event.eventType == AgentEventType.toolFinished,
            )
            .status,
        AgentEventStatus.failed,
      );

      // A control failure ends the task; there is no further model step.
      expect(harness.engine.prompts, hasLength(2));

      final persisted = [
        call.resultJson ?? '',
        call.errorDetails ?? '',
        task?.errorDetails ?? '',
        ...events.map((event) => event.description),
      ].join('\n');
      expectNoRawDetails(persisted, ['RAW_SECRET', 'permission UI crashed']);
    });

    test(
      'cancellation while awaiting domain permission closes the tool call',
      () async {
        final promptStarted = Completer<void>();
        final permissionGate = Completer<bool>();
        final harness = await DomainHarness.create(
          risk: ToolRisk.destructive,
          permissionMode: PermissionPromptMode.askDestructive,
        );
        addTearDown(harness.close);
        harness.engine
          ..enqueueUnderstanding()
          ..enqueueToolCall(_domainToolName, arguments: _domainArguments)
          ..enqueueFinalAnswer();

        final future = harness.run(
          onPermissionRequest: (_) {
            promptStarted.complete();
            return permissionGate.future;
          },
        );

        await promptStarted.future;
        await harness.runner.cancelActiveTask();
        final result = await future;
        permissionGate.complete(true);

        expect(result.status, AgentTaskStatus.cancelled);
        expect(harness.service.calls, 0);
        expect(harness.permissionRequests, hasLength(1));

        final call = (await harness.toolCalls(result.taskId)).single;
        expectToolCall(
          call,
          toolName: _domainToolName,
          risk: ToolRisk.destructive,
          approvalState: ApprovalState.denied,
          argumentsJson: jsonEncode(_domainArguments),
          resultJson: null,
          errorDetails: 'Cancelled before tool execution',
          checkResultJson: true,
          checkErrorDetails: true,
        );

        final task = await harness.task(result.taskId);
        expect(task?.status, AgentTaskStatus.cancelled);
        expect(task?.errorDetails, isNull);

        final events = await harness.events(result.taskId);
        expectEventTypes(events, [
          AgentEventType.taskStarted,
          AgentEventType.toolStarted,
          AgentEventType.permissionRequested,
          AgentEventType.permissionResolved,
          AgentEventType.toolFinished,
          AgentEventType.taskCancelled,
        ]);
        expectSequencesMonotonic(events);
        expect(
          events
              .firstWhere(
                (event) => event.eventType == AgentEventType.permissionResolved,
              )
              .status,
          AgentEventStatus.cancelled,
        );
        expect(
          events
              .firstWhere(
                (event) => event.eventType == AgentEventType.toolFinished,
              )
              .status,
          AgentEventStatus.cancelled,
        );
        expect(harness.engine.prompts, hasLength(2));
      },
    );

    test('cancellation after domain approval prevents execution', () async {
      final database = createTestDatabase();
      late AgentRunner runner;
      final toolCallDao = _CancellingApprovalToolCallDao(
        database,
        onApproved: () => runner.cancelActiveTask(),
      );
      final harness = await DomainHarness.create(
        risk: ToolRisk.destructive,
        permissionMode: PermissionPromptMode.askDestructive,
        database: database,
        toolCallDao: toolCallDao,
      );
      addTearDown(harness.close);
      runner = harness.runner;
      harness.engine
        ..enqueueUnderstanding()
        ..enqueueToolCall(_domainToolName, arguments: _domainArguments)
        ..enqueueFinalAnswer();

      final result = await harness.run(onPermissionRequest: (_) async => true);

      expect(result.status, AgentTaskStatus.cancelled);
      expect(harness.service.calls, 0);
      expect(harness.permissionRequests, hasLength(1));

      final call = (await harness.toolCalls(result.taskId)).single;
      expectToolCall(
        call,
        toolName: _domainToolName,
        risk: ToolRisk.destructive,
        approvalState: ApprovalState.approved,
        argumentsJson: jsonEncode(_domainArguments),
        resultJson: null,
        errorDetails: 'Cancelled before tool execution',
        checkResultJson: true,
        checkErrorDetails: true,
      );

      final task = await harness.task(result.taskId);
      expect(task?.status, AgentTaskStatus.cancelled);
      expect(task?.errorDetails, isNull);

      final events = await harness.events(result.taskId);
      expectEventTypes(events, [
        AgentEventType.taskStarted,
        AgentEventType.toolStarted,
        AgentEventType.permissionRequested,
        AgentEventType.permissionResolved,
        AgentEventType.toolFinished,
        AgentEventType.taskCancelled,
      ]);
      expectSequencesMonotonic(events);
      expect(
        events
            .firstWhere(
              (event) => event.eventType == AgentEventType.permissionResolved,
            )
            .status,
        AgentEventStatus.success,
      );
      expect(
        events
            .firstWhere(
              (event) => event.eventType == AgentEventType.toolFinished,
            )
            .status,
        AgentEventStatus.cancelled,
      );
      expect(harness.engine.prompts, hasLength(2));
    });
  });

  group('invalid domain arguments', () {
    const cases = <String, Map<String, Object?>>{
      'missing required argument': {},
      'wrong argument type': {'value': 7},
      'unexpected argument': {'value': 'hello', 'extra': true},
    };

    for (final mode in [
      PermissionPromptMode.askDestructive,
      PermissionPromptMode.neverAsk,
    ]) {
      for (final entry in cases.entries) {
        test('$mode rejects ${entry.key} safely', () async {
          final scenario = await _runDomainTool(
            mode: mode,
            risk: ToolRisk.safe,
            approve: true,
            calls: [entry.value],
          );

          await _expectInvalidArguments(scenario, arguments: entry.value);
        });
      }
    }
  });

  group('domain tool execution failures', () {
    test('service failure is audited safely and the task recovers', () async {
      final scenario = await _runDomainTool(
        mode: PermissionPromptMode.askDestructive,
        risk: ToolRisk.safe,
        approve: true,
        storeError: StateError('RAW_SECRET_SERVICE'),
      );

      await _expectExecutionFailure(
        scenario,
        serviceCalls: 1,
        secrets: const ['RAW_SECRET_SERVICE'],
      );
    });

    test('Auto mode still audits a service failure safely', () async {
      final scenario = await _runDomainTool(
        mode: PermissionPromptMode.neverAsk,
        risk: ToolRisk.safe,
        approve: true,
        storeError: StateError('RAW_SECRET_AUTO'),
      );

      await _expectExecutionFailure(
        scenario,
        serviceCalls: 1,
        secrets: const ['RAW_SECRET_AUTO'],
      );
    });

    test('tool failure is audited safely before the service runs', () async {
      final scenario = await _runDomainTool(
        mode: PermissionPromptMode.askDestructive,
        risk: ToolRisk.safe,
        approve: true,
        executionError: ArgumentError('RAW_SECRET_TOOL'),
      );

      await _expectExecutionFailure(
        scenario,
        serviceCalls: 0,
        secrets: const ['RAW_SECRET_TOOL'],
      );
    });

    test('a known ToolException keeps its structured failure', () async {
      final scenario = await _runDomainTool(
        mode: PermissionPromptMode.askDestructive,
        risk: ToolRisk.safe,
        approve: true,
        executionError: const ToolExecutionException('RAW_SECRET_KNOWN'),
      );

      await _expectExecutionFailure(
        scenario,
        serviceCalls: 0,
        secrets: const ['RAW_SECRET_KNOWN'],
      );
    });

    test('an unexpected tool exception never leaks its details', () async {
      final scenario = await _runDomainTool(
        mode: PermissionPromptMode.askDestructive,
        risk: ToolRisk.safe,
        approve: true,
        executionError: _UnexpectedDomainException('RAW_SECRET_UNEXPECTED'),
      );

      await _expectExecutionFailure(
        scenario,
        serviceCalls: 0,
        secrets: const ['RAW_SECRET_UNEXPECTED', '_UnexpectedDomainException'],
      );
    });
  });

  group('cancellation during domain execution', () {
    test('cancellation during tool execution lets the call finish', () async {
      final started = Completer<void>();
      final release = Completer<void>();
      final harness = await DomainHarness.create(
        risk: ToolRisk.safe,
        permissionMode: PermissionPromptMode.neverAsk,
        beforeExecute: () async {
          started.complete();
          await release.future;
        },
      );
      addTearDown(harness.close);
      harness.engine
        ..enqueueUnderstanding()
        ..enqueueToolCall(_domainToolName, arguments: _domainArguments)
        ..enqueueFinalAnswer();

      final future = harness.run();
      await started.future;
      expect(harness.tool.sawFileSystem, isFalse);
      await harness.runner.cancelActiveTask();
      release.complete();
      final result = await future;

      await _expectCancelledDuringExecution((harness: harness, result: result));
    });

    test('cancellation after the service starts is not a rollback', () async {
      final serviceStarted = Completer<void>();
      final release = Completer<void>();
      final harness = await DomainHarness.create(
        risk: ToolRisk.safe,
        permissionMode: PermissionPromptMode.askDestructive,
        beforeStore: () async {
          serviceStarted.complete();
          await release.future;
        },
      );
      addTearDown(harness.close);
      harness.engine
        ..enqueueUnderstanding()
        ..enqueueToolCall(_domainToolName, arguments: _domainArguments)
        ..enqueueFinalAnswer();

      final future = harness.run();
      await serviceStarted.future;
      expect(harness.service.calls, 1);
      await harness.runner.cancelActiveTask();
      release.complete();
      final result = await future;

      await _expectCancelledDuringExecution((harness: harness, result: result));
    });
  });

  group('domain tool availability', () {
    const requiresFileSystem = ToolAvailability(
      requiredCapabilities: {ToolCapability.fileSystem},
    );

    test(
      'an unavailable domain tool is not offered and fails as unknown',
      () async {
        final harness = await DomainHarness.create(
          availability: requiresFileSystem,
        );
        addTearDown(harness.close);
        harness.engine
          ..enqueueUnderstanding()
          ..enqueueToolCall(_domainToolName, arguments: _domainArguments)
          ..enqueueFinalAnswer();

        final result = await harness.run();

        expect(result.status, AgentTaskStatus.completed);
        expect(result.finalAnswer, 'Done');
        expect(harness.service.calls, 0);
        expect(harness.tool.sawFileSystem, isNull);
        expect(harness.permissionRequests, isEmpty);

        // The filtered registry does not offer the tool to the model.
        expect(harness.engine.prompts.first, isNot(contains(_domainToolName)));
        expect(harness.engine.prompts[1], isNot(contains(_domainToolName)));

        final call = (await harness.toolCalls(result.taskId)).single;
        final audit = jsonEncode({
          'status': 'error',
          'error_code': ToolErrorCode.unknownTool,
          'message':
              'Unknown tool: "$_domainToolName". '
              'Use one of the tools listed in the prompt.',
          'diagnostic': {'type': 'UnknownToolException'},
        });
        expectToolCall(
          call,
          toolName: _domainToolName,
          risk: 'unknown',
          approvalState: ApprovalState.notRequired,
          argumentsJson: jsonEncode(_domainArguments),
          resultJson: audit,
          errorDetails: 'The assistant tried to use an unavailable tool.',
          checkResultJson: true,
          checkErrorDetails: true,
        );

        final events = await harness.events(result.taskId);
        expectEventTypes(events, [
          AgentEventType.taskStarted,
          AgentEventType.toolStarted,
          AgentEventType.toolFinished,
          AgentEventType.taskCompleted,
        ]);
        expectSequencesMonotonic(events);
        expect(
          events
              .firstWhere(
                (event) => event.eventType == AgentEventType.toolFinished,
              )
              .status,
          AgentEventStatus.failed,
        );

        expectObservation(
          lastObservationFromPrompt(harness.engine.prompts.last),
          isError: true,
          errorCode: ToolErrorCode.unknownTool,
        );
        expectNoRawDetails(harness.engine.prompts.last, [
          'ToolCapability',
          'requiredCapabilities',
          'availableIn',
        ]);
        expect(
          (await harness.task(result.taskId))?.status,
          AgentTaskStatus.completed,
        );
      },
    );

    test('Auto mode still rejects an unavailable domain tool', () async {
      final harness = await DomainHarness.create(
        availability: requiresFileSystem,
        permissionMode: PermissionPromptMode.neverAsk,
      );
      addTearDown(harness.close);
      harness.engine
        ..enqueueUnderstanding()
        ..enqueueToolCall(_domainToolName, arguments: _domainArguments)
        ..enqueueFinalAnswer();

      final result = await harness.run();

      expect(result.status, AgentTaskStatus.completed);
      expect(harness.service.calls, 0);
      expect(harness.permissionRequests, isEmpty);
      final call = (await harness.toolCalls(result.taskId)).single;
      expect(call.approvalState, ApprovalState.notRequired);
      expect(call.resultJson, contains(ToolErrorCode.unknownTool));
      expectObservation(
        lastObservationFromPrompt(harness.engine.prompts.last),
        isError: true,
        errorCode: ToolErrorCode.unknownTool,
      );
    });

    test('an available domain tool runs in the matching environment', () async {
      final root = await Directory.systemTemp.createTemp('m1_t5_domain_');
      addTearDown(() async {
        if (await root.exists()) await root.delete(recursive: true);
      });
      final fileSystem = await TempDirectoryFileSystem.open(root);
      final harness = await DomainHarness.create(
        availability: requiresFileSystem,
      );
      addTearDown(harness.close);
      harness.engine
        ..enqueueUnderstanding()
        ..enqueueToolCall(_domainToolName, arguments: _domainArguments)
        ..enqueueFinalAnswer();

      final result = await harness.run(fileSystem: fileSystem);

      expect(result.status, AgentTaskStatus.completed);
      expect(harness.service.calls, 1);
      expect(harness.tool.sawFileSystem, isTrue);
      expect(harness.permissionRequests, isEmpty);
      expect(harness.engine.prompts.first, contains(_domainToolName));

      final call = (await harness.toolCalls(result.taskId)).single;
      expectToolCall(
        call,
        toolName: _domainToolName,
        risk: ToolRisk.safe,
        approvalState: ApprovalState.notRequired,
        argumentsJson: jsonEncode(_domainArguments),
        resultJson: jsonEncode({'stored': 'stored:hello'}),
        checkErrorDetails: true,
      );

      final events = await harness.events(result.taskId);
      expectEventTypes(events, [
        AgentEventType.taskStarted,
        AgentEventType.toolStarted,
        AgentEventType.toolFinished,
        AgentEventType.taskCompleted,
      ]);
      expectSequencesMonotonic(events);
      expect(
        events
            .firstWhere(
              (event) => event.eventType == AgentEventType.toolFinished,
            )
            .status,
        AgentEventStatus.success,
      );

      expectObservation(
        lastObservationFromPrompt(harness.engine.prompts.last),
        isError: false,
        output: {'stored': 'stored:hello'},
      );
      expect(
        (await harness.task(result.taskId))?.status,
        AgentTaskStatus.completed,
      );
    });
  });

  group('Notes write tools', () {
    Future<_NotesHarness> createNotesHarness({
      String permissionMode = PermissionPromptMode.askDestructive,
      NotesService Function(AppDatabase database)? serviceFactory,
    }) async {
      final harness = await _NotesHarness.create(
        permissionMode: permissionMode,
        serviceFactory: serviceFactory,
      );
      addTearDown(harness.close);
      return harness;
    }

    test('ask-for-risky approval executes and audits exact arguments', () async {
      final harness = await createNotesHarness();
      const arguments = <String, Object?>{
        'title': 'Audit',
        'content': 'Body',
      };
      harness.engine
        ..enqueueUnderstanding()
        ..enqueueToolCall('create_note', arguments: arguments)
        ..enqueueFinalAnswer();

      final result = await harness.run(
        onPermissionDecision: (_) async => ToolPermissionGrant.allowOnce,
      );

      expect(result.status, AgentTaskStatus.completed);
      final request = harness.permissionRequests.single;
      expect(request.toolName, 'create_note');
      expect(request.risk, ToolRisk.destructive);
      expect(request.arguments, arguments);

      final call = (await harness.toolCalls(result.taskId)).single;
      expect(call.toolName, 'create_note');
      expect(call.riskLevel, ToolRisk.destructive);
      expect(jsonDecode(call.argumentsJson), arguments);
      expect(call.approvalState, ApprovalState.approved);
      expect(call.errorDetails, isNull);
      final auditResult = jsonDecode(call.resultJson!) as Map<String, Object?>;
      expect(auditResult['created'], isTrue);
      expect(auditResult['title'], 'Audit');
      expect(auditResult.containsKey('content'), isFalse);
      expect(
        (await harness.database.notesDao.getActiveNotes()).single.title,
        'Audit',
      );

      final events = await harness.events(result.taskId);
      expectEventTypes(events, [
        AgentEventType.taskStarted,
        AgentEventType.toolStarted,
        AgentEventType.permissionRequested,
        AgentEventType.permissionResolved,
        AgentEventType.toolFinished,
        AgentEventType.taskCompleted,
      ]);
      expect(
        events
            .firstWhere(
              (event) => event.eventType == AgentEventType.toolFinished,
            )
            .status,
        AgentEventStatus.success,
      );
      expectObservation(lastObservationFromPrompt(harness.engine.prompts.last), isError: false);
    });

    test('ask-for-risky denial creates nothing and is audited', () async {
      final harness = await createNotesHarness();
      harness.engine
        ..enqueueUnderstanding()
        ..enqueueToolCall('create_note', arguments: const {'content': 'Body'})
        ..enqueueFinalAnswer();

      final result = await harness.run(
        onPermissionDecision: (_) async => ToolPermissionGrant.deny,
      );

      expect(result.status, AgentTaskStatus.completed);
      expect(await harness.database.notesDao.getActiveNotes(), isEmpty);
      final call = (await harness.toolCalls(result.taskId)).single;
      expect(call.toolName, 'create_note');
      expect(call.riskLevel, ToolRisk.destructive);
      expect(call.approvalState, ApprovalState.denied);
      final auditResult = jsonDecode(call.resultJson!) as Map<String, Object?>;
      expect(auditResult['error_code'], ToolErrorCode.permissionDenied);
      expect(call.errorDetails, 'Permission was denied for "create_note".');
      expectObservation(
        lastObservationFromPrompt(harness.engine.prompts.last),
        isError: true,
        errorCode: ToolErrorCode.permissionDenied,
      );
    });

    test('ask-every-time prompts for every call', () async {
      final harness = await createNotesHarness(
        permissionMode: PermissionPromptMode.askEveryTime,
      );
      harness.engine
        ..enqueueUnderstanding()
        ..enqueueToolCall('create_note', arguments: const {'content': 'First'})
        ..enqueueToolCall('create_note', arguments: const {'content': 'Second'})
        ..enqueueFinalAnswer();

      final result = await harness.run(
        onPermissionDecision: (_) async => ToolPermissionGrant.allowForTask,
      );

      expect(result.status, AgentTaskStatus.completed);
      expect(harness.permissionRequests, hasLength(2));
      expect(
        harness.permissionRequests.map((request) => request.toolName),
        everyElement('create_note'),
      );
      final calls = await harness.toolCalls(result.taskId);
      expect(calls, hasLength(2));
      expect(
        calls.map((call) => call.approvalState),
        everyElement(ApprovalState.approved),
      );
      expect(await harness.database.notesDao.getActiveNotes(), hasLength(2));
    });

    test('never-ask runs the write tool without prompting', () async {
      final harness = await createNotesHarness(
        permissionMode: PermissionPromptMode.neverAsk,
      );
      harness.engine
        ..enqueueUnderstanding()
        ..enqueueToolCall('delete_note', arguments: const {'id': 'missing'})
        ..enqueueFinalAnswer();

      final result = await harness.run();

      expect(result.status, AgentTaskStatus.completed);
      expect(harness.permissionRequests, isEmpty);
      final call = (await harness.toolCalls(result.taskId)).single;
      expect(call.approvalState, ApprovalState.notRequired);
      expect(call.riskLevel, ToolRisk.destructive);
    });

    test('invalid arguments are rejected without a permission prompt', () async {
      final harness = await createNotesHarness();
      harness.engine
        ..enqueueUnderstanding()
        ..enqueueToolCall('create_note', arguments: const {'content': 1})
        ..enqueueFinalAnswer();

      final result = await harness.run(
        onPermissionDecision: (_) async {
          throw StateError('permission prompt must not happen');
        },
      );

      expect(result.status, AgentTaskStatus.completed);
      expect(harness.permissionRequests, isEmpty);
      expect(await harness.database.notesDao.getActiveNotes(), isEmpty);
      final call = (await harness.toolCalls(result.taskId)).single;
      expect(call.approvalState, ApprovalState.notRequired);
      final auditResult = jsonDecode(call.resultJson!) as Map<String, Object?>;
      expect(auditResult['error_code'], ToolErrorCode.invalidArguments);
      expect(
        call.errorDetails,
        '"create_note" could not run because its input was invalid.',
      );
      expectObservation(
        lastObservationFromPrompt(harness.engine.prompts.last),
        isError: true,
        errorCode: ToolErrorCode.invalidArguments,
      );
    });

    test('unexpected service errors stay out of the model and audit', () async {
      final harness = await createNotesHarness(
        permissionMode: PermissionPromptMode.neverAsk,
        serviceFactory: (database) => _FailingNotesService(database.notesDao),
      );
      harness.engine
        ..enqueueUnderstanding()
        ..enqueueToolCall('create_note', arguments: const {'content': 'Body'})
        ..enqueueFinalAnswer();

      final result = await harness.run();

      expect(result.status, AgentTaskStatus.completed);
      final call = (await harness.toolCalls(result.taskId)).single;
      final auditResult = jsonDecode(call.resultJson!) as Map<String, Object?>;
      expect(auditResult['error_code'], ToolErrorCode.executionFailed);
      expect(call.errorDetails, '"create_note" could not complete.');
      expectNoRawDetails(
        [
          call.resultJson ?? '',
          call.errorDetails ?? '',
          harness.engine.prompts.last,
        ].join('\n'),
        ['raw database detail', '/private/path'],
      );
      expectObservation(
        lastObservationFromPrompt(harness.engine.prompts.last),
        isError: true,
        errorCode: ToolErrorCode.executionFailed,
      );
    });

    test('cancellation while awaiting permission prevents execution', () async {
      final harness = await createNotesHarness();
      harness.engine
        ..enqueueUnderstanding()
        ..enqueueToolCall('create_note', arguments: const {'content': 'Body'})
        ..enqueueFinalAnswer();
      final promptStarted = Completer<void>();
      final permissionGate = Completer<ToolPermissionGrant>();

      final future = harness.run(
        onPermissionDecision: (_) {
          promptStarted.complete();
          return permissionGate.future;
        },
      );

      await promptStarted.future;
      await harness.runner.cancelActiveTask();
      final result = await future;
      permissionGate.complete(ToolPermissionGrant.allowOnce);

      expect(result.status, AgentTaskStatus.cancelled);
      expect(await harness.database.notesDao.getActiveNotes(), isEmpty);
      final call = (await harness.toolCalls(result.taskId)).single;
      expect(call.toolName, 'create_note');
      expect(call.riskLevel, ToolRisk.destructive);
      expect(call.approvalState, ApprovalState.denied);
      expect(call.resultJson, isNull);
      expect(call.errorDetails, 'Cancelled before tool execution');

      final events = await harness.events(result.taskId);
      expect(events.last.eventType, AgentEventType.taskCancelled);
      expect(
        events
            .firstWhere(
              (event) => event.eventType == AgentEventType.toolFinished,
            )
            .status,
        AgentEventStatus.cancelled,
      );
    });
  });
}

/// Minimal Notes-backed agent harness for the write-tool integration matrix.
class _NotesHarness {
  _NotesHarness._({
    required this.database,
    required this.engine,
    required this.runner,
  });

  final AppDatabase database;
  final ScriptedInferenceEngine engine;
  final AgentRunner runner;

  /// Every permission prompt the runner asked for, in order.
  final List<ToolPermissionRequest> permissionRequests = [];

  static Future<_NotesHarness> create({
    required String permissionMode,
    NotesService Function(AppDatabase database)? serviceFactory,
  }) async {
    final database = createTestDatabase();
    final service = serviceFactory?.call(database) ??
        NotesService(
          database.notesDao,
          journal: database.domainActionJournalDao,
        );
    final registry = createAgentToolRegistry(
      domainTools: [
        CreateNoteTool(service),
        UpdateNoteTool(service),
        DeleteNoteTool(service),
      ],
    );
    final settingsRepository = SettingsRepository(database.settingsDao);
    await settingsRepository.setPermissionPromptMode(permissionMode);
    final engine = ScriptedInferenceEngine();
    final runner = AgentRunner(
      inferenceEngine: engine,
      toolRegistry: registry,
      taskRepository: AgentTaskRepository(database.agentTaskDao),
      eventRepository: AgentEventRepository(database.agentEventDao),
      toolCallDao: database.agentToolCallDao,
      settingsRepository: settingsRepository,
    );
    return _NotesHarness._(
      database: database,
      engine: engine,
      runner: runner,
    );
  }

  Future<AgentRunResult> run({
    Future<bool> Function(ToolPermissionRequest)? onPermissionRequest,
    Future<ToolPermissionGrant> Function(ToolPermissionRequest)?
    onPermissionDecision,
  }) {
    return runner.runTask(
      userRequest: 'Manage a note',
      onUnderstandingConfirmation: (_) async =>
          const UnderstandingDecision.approve(),
      onPermissionRequest: onPermissionRequest == null
          ? null
          : (request) {
              permissionRequests.add(request);
              return onPermissionRequest(request);
            },
      onPermissionDecision: onPermissionDecision == null
          ? null
          : (request) {
              permissionRequests.add(request);
              return onPermissionDecision(request);
            },
    );
  }

  Future<List<AgentToolCall>> toolCalls(String taskId) =>
      database.agentToolCallDao.getForTask(taskId);

  Future<List<AgentEvent>> events(String taskId) =>
      AgentEventRepository(database.agentEventDao).getForTask(taskId);

  Future<void> close() => database.close();
}

/// Notes service whose unexpected persistence failure must stay hidden.
class _FailingNotesService extends NotesService {
  _FailingNotesService(super.dao);

  @override
  Future<Note> createNote({
    String? title,
    required String content,
    JournalContext? journal,
  }) async {
    throw Exception('raw database detail: /private/path');
  }
}
