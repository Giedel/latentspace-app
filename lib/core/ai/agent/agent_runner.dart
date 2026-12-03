import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../database/app_database.dart';
import '../../database/daos/agent_tool_call_dao.dart';
import '../../database/repositories/agent_event_repository.dart';
import '../../database/repositories/agent_task_repository.dart';
import '../../database/repositories/settings_repository.dart';
import '../../filesystem/file_snapshot_service.dart';
import '../../filesystem/sandbox_file_system.dart';
import '../runtime/interfaces/inference_engine.dart';
import 'agent_prompt_builder.dart';
import 'agent_response.dart';
import 'agent_runner_models.dart';
import 'agent_status.dart';
import 'tools/agent_tool.dart';
import 'tools/tool_arguments.dart';
import 'tools/tool_exceptions.dart';
import 'tools/tool_executor.dart';
import 'tools/tool_permissions.dart';
import 'tools/tool_registry.dart';

/// Coordinates understanding confirmation, permission enforcement, inference,
/// and bounded tool execution for a single active agent task.
class AgentRunner {
  AgentRunner({
    required this.inferenceEngine,
    required this.toolRegistry,
    required this.taskRepository,
    required this.eventRepository,
    required this.toolCallDao,
    required this.settingsRepository,
    this.promptBuilder = const AgentPromptBuilder(),
    this.maxSteps = 10,
    this.maxUnderstandingRevisions = 5,
    Uuid? uuid,
  }) : _uuid = uuid ?? const Uuid() {
    if (maxSteps < 1) {
      throw ArgumentError.value(maxSteps, 'maxSteps', 'Must be at least 1');
    }
    if (maxUnderstandingRevisions < 1) {
      throw ArgumentError.value(
        maxUnderstandingRevisions,
        'maxUnderstandingRevisions',
        'Must be at least 1',
      );
    }
  }

  final InferenceEngine inferenceEngine;
  final ToolRegistry toolRegistry;
  final AgentTaskRepository taskRepository;
  final AgentEventRepository eventRepository;
  final AgentToolCallDao toolCallDao;
  final SettingsRepository settingsRepository;
  final AgentPromptBuilder promptBuilder;
  final int maxSteps;
  final int maxUnderstandingRevisions;
  final Uuid _uuid;

  String? _activeTaskId;
  bool _cancelRequested = false;
  bool _isGenerating = false;

  bool get isRunning => _activeTaskId != null;
  String? get activeTaskId => _activeTaskId;

  /// Requests cancellation of the currently active task, if any.
  Future<void> cancelActiveTask() async {
    if (_activeTaskId == null) return;
    _cancelRequested = true;
    if (_isGenerating) {
      await inferenceEngine.cancel();
    }
  }

  /// Runs one task from understanding approval through bounded tool execution.
  ///
  /// Throws [AgentRunnerBusyException] if another task is already active.
  Future<AgentRunResult> runTask({
    required String userRequest,
    required String workspaceId,
    String? workspaceLabel,
    String? title,
    required SandboxFileSystem fileSystem,
    FileSnapshotService? snapshots,
    required UnderstandingConfirmationHandler onUnderstandingConfirmation,
    ToolPermissionHandler? onPermissionRequest,
  }) async {
    if (_activeTaskId != null) {
      throw AgentRunnerBusyException(
        'Another agent task is already active ($_activeTaskId)',
      );
    }
    final existingActive = await taskRepository.findActiveTask();
    if (existingActive != null) {
      throw AgentRunnerBusyException(
        'Another active task exists in storage (${existingActive.id})',
      );
    }

    final task = await taskRepository.create(
      userRequest: userRequest,
      workspaceId: workspaceId,
      workspaceLabel: workspaceLabel,
      title: title,
    );
    _activeTaskId = task.id;
    _cancelRequested = false;

    try {
      final attempt = task.attemptCount;
      final approved = await _confirmUnderstanding(
        task: task,
        attempt: attempt,
        onUnderstandingConfirmation: onUnderstandingConfirmation,
      );
      if (_cancelRequested) {
        return await _cancelTask(task.id, attempt);
      }
      if (approved == null) {
        return await _failTask(
          task.id,
          attempt,
          'Understanding was not approved within $maxUnderstandingRevisions revisions',
        );
      }

      await taskRepository.markRunning(task.id);
      await eventRepository.append(
        taskId: task.id,
        attemptNumber: attempt,
        eventType: AgentEventType.taskStarted,
        description: 'Task execution started after understanding approval.',
        status: AgentEventStatus.running,
      );

      final permissionMode = await settingsRepository.getTaskPermissionMode();
      final policy = _policyForMode(permissionMode);
      final executor = ToolExecutor(registry: toolRegistry, policy: policy);

      return await _executeLoop(
        task: task,
        attempt: attempt,
        approvedUnderstanding: approved,
        fileSystem: fileSystem,
        snapshots: snapshots,
        policy: policy,
        executor: executor,
        onPermissionRequest: onPermissionRequest,
      );
    } on _TaskCancelledSignal {
      return _cancelTask(task.id, task.attemptCount);
    } on InferenceEngineException catch (error) {
      return _failTask(task.id, task.attemptCount, error.toString());
    } catch (error) {
      return _failTask(task.id, task.attemptCount, error.toString());
    } finally {
      _activeTaskId = null;
      _isGenerating = false;
      _cancelRequested = false;
    }
  }

  Future<UnderstandingProposal?> _confirmUnderstanding({
    required AgentTask task,
    required int attempt,
    required UnderstandingConfirmationHandler onUnderstandingConfirmation,
  }) async {
    final corrections = <String>[];
    for (var revision = 0; revision < maxUnderstandingRevisions; revision++) {
      _throwIfCancelled();
      final prompt = promptBuilder.buildUnderstandingPrompt(
        userRequest: task.userRequest,
        tools: toolRegistry.all,
        userCorrections: corrections,
      );
      final raw = await _generateText(prompt);
      _throwIfCancelled();

      final proposal = AgentResponseParser.parseUnderstanding(raw);
      final decision = await onUnderstandingConfirmation(proposal);
      _throwIfCancelled();

      switch (decision.action) {
        case UnderstandingAction.approve:
          return proposal;
        case UnderstandingAction.cancel:
          _cancelRequested = true;
          return null;
        case UnderstandingAction.correct:
          corrections.add(decision.correction!);
      }
    }
    return null;
  }

  Future<AgentRunResult> _executeLoop({
    required AgentTask task,
    required int attempt,
    required UnderstandingProposal approvedUnderstanding,
    required SandboxFileSystem fileSystem,
    required FileSnapshotService? snapshots,
    required ToolPermissionPolicy policy,
    required ToolExecutor executor,
    required ToolPermissionHandler? onPermissionRequest,
  }) async {
    final observations = <AgentStepObservation>[];
    String? parseErrorFeedback;

    for (var step = 1; step <= maxSteps; step++) {
      _throwIfCancelled();
      final prompt = promptBuilder.buildExecutionPrompt(
        userRequest: task.userRequest,
        approvedUnderstanding: approvedUnderstanding,
        tools: toolRegistry.all,
        observations: observations,
        parseErrorFeedback: parseErrorFeedback,
      );
      final raw = await _generateText(prompt);
      _throwIfCancelled();

      final AgentModelResponse parsed;
      try {
        parsed = AgentResponseParser.parseStep(raw);
        parseErrorFeedback = null;
      } on AgentResponseParseException catch (error) {
        parseErrorFeedback = error.message;
        continue;
      }

      switch (parsed) {
        case FinalAnswerResponse(:final answer):
          final now = DateTime.now();
          await taskRepository.markCompleted(
            task.id,
            resultPayload: answer,
            completedAt: now,
          );
          await eventRepository.append(
            taskId: task.id,
            attemptNumber: attempt,
            eventType: AgentEventType.taskCompleted,
            description: 'Task completed.',
            status: AgentEventStatus.success,
            completedAt: now,
          );
          return AgentRunResult(
            taskId: task.id,
            status: AgentTaskStatus.completed,
            finalAnswer: answer,
            stepsUsed: step,
            understanding: approvedUnderstanding,
          );
        case ToolCallResponse():
          final observation = await _executeToolStep(
            task: task,
            attempt: attempt,
            call: parsed,
            fileSystem: fileSystem,
            snapshots: snapshots,
            policy: policy,
            executor: executor,
            onPermissionRequest: onPermissionRequest,
          );
          observations.add(observation);
      }
    }

    return _failTask(
      task.id,
      attempt,
      'Execution limit reached ($maxSteps steps) without a final answer',
      stepsUsed: maxSteps,
      understanding: approvedUnderstanding,
    );
  }

  Future<AgentStepObservation> _executeToolStep({
    required AgentTask task,
    required int attempt,
    required ToolCallResponse call,
    required SandboxFileSystem fileSystem,
    required FileSnapshotService? snapshots,
    required ToolPermissionPolicy policy,
    required ToolExecutor executor,
    required ToolPermissionHandler? onPermissionRequest,
  }) async {
    final toolCallId = _uuid.v4();
    final tool = toolRegistry.find(call.toolName);
    final risk = tool?.risk ?? 'unknown';
    final startedAt = DateTime.now();

    await toolCallDao.insertToolCall(
      AgentToolCallsCompanion.insert(
        id: toolCallId,
        taskId: task.id,
        toolName: call.toolName,
        riskLevel: Value(risk),
        argumentsJson: jsonEncode(call.arguments),
        approvalState: const Value(ApprovalState.pending),
        startedAt: startedAt,
      ),
    );
    await eventRepository.append(
      taskId: task.id,
      attemptNumber: attempt,
      eventType: AgentEventType.toolStarted,
      description: 'Running ${call.toolName}',
      status: AgentEventStatus.running,
      toolCallId: toolCallId,
      startedAt: startedAt,
    );

    var approvalState = ApprovalState.notRequired;
    if (tool != null) {
      final validationErrors = ToolArgumentValidator.validate(
        call.arguments,
        tool.parameterSchema,
      );
      if (validationErrors.isEmpty) {
        final decision = policy.evaluate(risk: tool.risk);
        if (decision.state == ApprovalState.pending) {
          approvalState = await _requestToolPermission(
            task: task,
            attempt: attempt,
            toolCallId: toolCallId,
            tool: tool,
            arguments: call.arguments,
            reason: decision.reason,
            onPermissionRequest: onPermissionRequest,
          );
        } else {
          approvalState = decision.state;
        }
      }
    }
    await toolCallDao.setApprovalState(toolCallId, approvalState);

    try {
      final result = await executor.execute(
        toolName: call.toolName,
        arguments: call.arguments,
        context: ToolContext(
          fileSystem: fileSystem,
          snapshots: snapshots,
          taskId: task.id,
          workspaceId: task.workspaceId,
          toolCallId: toolCallId,
        ),
        approvalState: approvalState,
      );
      final completedAt = DateTime.now();
      await toolCallDao.complete(
        toolCallId,
        resultJson: jsonEncode(result.toJson()),
        completedAt: completedAt,
      );
      await eventRepository.append(
        taskId: task.id,
        attemptNumber: attempt,
        eventType: AgentEventType.toolFinished,
        description: '${call.toolName} succeeded',
        status: AgentEventStatus.success,
        toolCallId: toolCallId,
        completedAt: completedAt,
      );
      return AgentStepObservation(
        toolName: call.toolName,
        arguments: call.arguments,
        output: result.toJson(),
        isError: false,
      );
    } on ToolException catch (error) {
      final completedAt = DateTime.now();
      await toolCallDao.complete(
        toolCallId,
        errorDetails: error.message,
        completedAt: completedAt,
      );
      await eventRepository.append(
        taskId: task.id,
        attemptNumber: attempt,
        eventType: AgentEventType.toolFinished,
        description: '${call.toolName} failed: ${error.message}',
        status: AgentEventStatus.failed,
        toolCallId: toolCallId,
        completedAt: completedAt,
      );
      return AgentStepObservation(
        toolName: call.toolName,
        arguments: call.arguments,
        output: {'error': error.message},
        isError: true,
      );
    }
  }

  Future<String> _requestToolPermission({
    required AgentTask task,
    required int attempt,
    required String toolCallId,
    required AgentTool tool,
    required Map<String, Object?> arguments,
    required String reason,
    required ToolPermissionHandler? onPermissionRequest,
  }) async {
    await taskRepository.markWaitingPermission(task.id);
    await eventRepository.append(
      taskId: task.id,
      attemptNumber: attempt,
      eventType: AgentEventType.permissionRequested,
      description: 'Permission requested for ${tool.name} (${tool.risk})',
      status: AgentEventStatus.running,
      toolCallId: toolCallId,
    );

    final granted = onPermissionRequest == null
        ? false
        : await onPermissionRequest(
            ToolPermissionRequest(
              taskId: task.id,
              toolCallId: toolCallId,
              toolName: tool.name,
              risk: tool.risk,
              arguments: arguments,
              reason: reason,
            ),
          );
    _throwIfCancelled();

    final resolved = granted ? ApprovalState.approved : ApprovalState.denied;
    await eventRepository.append(
      taskId: task.id,
      attemptNumber: attempt,
      eventType: AgentEventType.permissionResolved,
      description: '${tool.name} permission $resolved',
      status: granted ? AgentEventStatus.success : AgentEventStatus.failed,
      toolCallId: toolCallId,
      completedAt: DateTime.now(),
    );
    await taskRepository.markRunning(task.id);
    return resolved;
  }

  ToolPermissionPolicy _policyForMode(String mode) {
    if (mode == TaskPermissionMode.autonomous) {
      return const ToolPermissionPolicy(
        autoApproveRiskLevels: {ToolRisk.safe, ToolRisk.destructive},
      );
    }
    return const ToolPermissionPolicy(
      autoApproveRiskLevels: {ToolRisk.safe},
    );
  }

  Future<String> _generateText(String prompt) async {
    _isGenerating = true;
    final buffer = StringBuffer();
    try {
      await for (final chunk in inferenceEngine.generate(prompt)) {
        if (_cancelRequested) {
          throw const _TaskCancelledSignal();
        }
        buffer.write(chunk);
      }
      return buffer.toString();
    } finally {
      _isGenerating = false;
    }
  }

  void _throwIfCancelled() {
    if (_cancelRequested) {
      throw const _TaskCancelledSignal();
    }
  }

  Future<AgentRunResult> _cancelTask(String taskId, int attempt) async {
    final now = DateTime.now();
    await taskRepository.markCancelled(taskId, completedAt: now);
    await eventRepository.append(
      taskId: taskId,
      attemptNumber: attempt,
      eventType: AgentEventType.taskCancelled,
      description: 'Task was cancelled.',
      status: AgentEventStatus.cancelled,
      completedAt: now,
    );
    return AgentRunResult(
      taskId: taskId,
      status: AgentTaskStatus.cancelled,
    );
  }

  Future<AgentRunResult> _failTask(
    String taskId,
    int attempt,
    String errorDetails, {
    int stepsUsed = 0,
    UnderstandingProposal? understanding,
  }) async {
    final now = DateTime.now();
    await taskRepository.markFailed(
      taskId,
      errorDetails: errorDetails,
      completedAt: now,
    );
    await eventRepository.append(
      taskId: taskId,
      attemptNumber: attempt,
      eventType: AgentEventType.taskFailed,
      description: errorDetails,
      status: AgentEventStatus.failed,
      completedAt: now,
    );
    return AgentRunResult(
      taskId: taskId,
      status: AgentTaskStatus.failed,
      errorDetails: errorDetails,
      stepsUsed: stepsUsed,
      understanding: understanding,
    );
  }
}

class _TaskCancelledSignal implements Exception {
  const _TaskCancelledSignal();
}
