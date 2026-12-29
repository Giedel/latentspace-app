import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../database/app_database.dart';
import '../../database/daos/agent_tool_call_dao.dart';
import '../../database/repositories/agent_event_repository.dart';
import '../../database/repositories/agent_task_repository.dart';
import '../../database/repositories/settings_repository.dart';
import '../../filesystem/file_snapshot_service.dart';
import '../../filesystem/filesystem_action_journal.dart';
import '../../filesystem/sandbox_file_system.dart';
import '../../memory/memory_models.dart';
import '../../navigation/app_navigation_gateway.dart';
import '../../memory/memory_retriever.dart';
import '../application_knowledge/application_knowledge_models.dart';
import '../runtime/budget/inference_input_budget.dart';
import '../runtime/inference_coordinator.dart';
import '../runtime/inference_failure.dart';
import '../runtime/interfaces/inference_engine.dart';
import 'agent_prompt_builder.dart';
import 'agent_response.dart';
import 'agent_runner_models.dart';
import 'agent_status.dart';
import 'cancellation_manager.dart';
import 'gateway/action_session.dart';
import 'tools/agent_tool.dart';
import 'tools/tool_arguments.dart';
import 'tools/tool_exceptions.dart';
import 'tools/tool_executor.dart';
import 'tools/tool_outcome.dart';
import 'tools/tool_permissions.dart';
import 'tools/tool_registry.dart';

/// Coordinates understanding confirmation, permission enforcement, inference,
/// and bounded tool execution for a single active agent task.
class AgentRunner {
  AgentRunner({
    InferenceCoordinator? inferenceCoordinator,
    InferenceEngine? inferenceEngine,
    required this.toolRegistry,
    required this.taskRepository,
    required this.eventRepository,
    required this.toolCallDao,
    required this.settingsRepository,
    this.memoryRetriever,
    this.promptBuilder = const AgentPromptBuilder(),
    this.inferenceBudget,
    this.navigationGateway,
    this.maxSteps = 10,
    this.maxUnderstandingRevisions = 5,
    this.maxUnderstandingParseRetries = 3,
    this.generationTimeout,
    Uuid? uuid,
  }) : assert(
         (inferenceCoordinator == null) != (inferenceEngine == null),
         'Provide exactly one of inferenceCoordinator or inferenceEngine',
       ),
       inferenceCoordinator =
           inferenceCoordinator ?? InferenceCoordinator(inferenceEngine!),
       _uuid = uuid ?? const Uuid() {
    if (generationTimeout != null && generationTimeout! <= Duration.zero) {
      throw ArgumentError.value(
        generationTimeout,
        'generationTimeout',
        'Must be positive when provided',
      );
    }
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
    if (maxUnderstandingParseRetries < 1) {
      throw ArgumentError.value(
        maxUnderstandingParseRetries,
        'maxUnderstandingParseRetries',
        'Must be at least 1',
      );
    }
  }

  final InferenceCoordinator inferenceCoordinator;
  final ToolRegistry toolRegistry;
  final AgentTaskRepository taskRepository;
  final AgentEventRepository eventRepository;
  final AgentToolCallDao toolCallDao;
  final SettingsRepository settingsRepository;
  final MemoryRetriever? memoryRetriever;
  final AgentPromptBuilder promptBuilder;

  /// Shared prompt-budget policy; defaults to the application policy.
  final InferenceInputBudget? inferenceBudget;

  /// Supplies bounded current-page context only; never tool permissions.
  final AppNavigationGateway? navigationGateway;
  final int maxSteps;
  final int maxUnderstandingRevisions;
  final int maxUnderstandingParseRetries;

  /// Optional per-call generation timeout. Defaults to `null` (no timeout)
  /// so slower on-device models are not interrupted prematurely.
  final Duration? generationTimeout;
  final Uuid _uuid;

  bool _isBusy = false;
  String? _activeTaskId;
  final CancellationManager _cancellationManager = CancellationManager();
  InferenceOperation? _operation;
  bool _completionCommitted = false;

  bool get isRunning => _isBusy || _activeTaskId != null;
  String? get activeTaskId => _activeTaskId;

  /// Requests cancellation of the currently active task, if any.
  ///
  /// Unblocks pending understanding/permission/completion operations
  /// immediately and forwards cancellation to [inferenceEngine] when generation
  /// is active. Once completion has been committed, cancellation is a no-op.
  Future<void> cancelActiveTask({String? expectedTaskId}) async {
    if (expectedTaskId != null && expectedTaskId != _activeTaskId) return;
    if ((!_isBusy && _activeTaskId == null) || _completionCommitted) return;
    _cancellationManager.cancel();
    final operation = _operation;
    if (operation != null) await inferenceCoordinator.cancel(operation);
  }

  /// Runs one task from understanding approval through bounded tool execution.
  ///
  /// With [actions], steps come from native tool calls instead: there is no
  /// understanding step, and the task is only created once the model asks to
  /// run a tool. Until then the result has an empty task id.
  ///
  /// Throws [AgentRunnerBusyException] if another task is already active.
  Future<AgentRunResult> runTask({
    required String userRequest,
    String? workspaceId,
    String? workspaceLabel,
    String? conversationId,
    String? title,
    String? userMessageId,
    String? assistantMessageId,
    List<String> conversationContext = const [],
    List<MemoryHit>? memorySnapshot,
    ActionSession? actions,
    SandboxFileSystem? fileSystem,
    FileSnapshotService? snapshots,
    FilesystemActionJournal? filesystemActions,
    required UnderstandingConfirmationHandler onUnderstandingConfirmation,
    ToolPermissionHandler? onPermissionRequest,
    ToolPermissionDecisionHandler? onPermissionDecision,
    void Function(String taskId)? onTaskCreated,
  }) async {
    if (onPermissionRequest != null && onPermissionDecision != null) {
      throw ArgumentError(
        'Provide either onPermissionRequest or onPermissionDecision, not both.',
      );
    }
    if (_isBusy || _activeTaskId != null) {
      throw AgentRunnerBusyException(
        'Another agent task is already active (${_activeTaskId ?? 'starting'})',
      );
    }
    _isBusy = true;
    _completionCommitted = false;
    _cancellationManager.begin();

    String? createdTaskId;
    var attempt = 1;
    var stepsUsed = 0;
    UnderstandingProposal? approvedUnderstanding;

    try {
      final existingActive = await taskRepository.findActiveTask();
      if (existingActive != null) {
        throw AgentRunnerBusyException(
          'Another active task exists in storage (${existingActive.id})',
        );
      }

      AgentModelResponse? firstStep;
      if (actions != null) {
        final started = await _firstAction(actions);
        if (started.result case final result?) return result;
        firstStep = started.step;
      }

      final task = await taskRepository.create(
        userRequest: userRequest,
        workspaceId: workspaceId,
        workspaceLabel: workspaceLabel,
        conversationId: conversationId,
        title: title,
        userMessageId: userMessageId,
        assistantMessageId: assistantMessageId,
      );
      createdTaskId = task.id;
      attempt = task.attemptCount;
      _activeTaskId = task.id;
      // Optional, backward-compatible hook so callers (e.g. the C3 session
      // controller) can subscribe to persisted progress immediately. It only
      // exposes the task id and never touches execution or permission flow.
      onTaskCreated?.call(task.id);

      final environment = ToolEnvironment(
        capabilities: {if (fileSystem != null) ToolCapability.fileSystem},
      );
      final registry = _toolRegistryFor(environment);
      final relevantMemories = actions != null
          ? const <MemoryHit>[]
          : memorySnapshot != null
          ? List<MemoryHit>.unmodifiable(memorySnapshot)
          : memoryRetriever == null
          ? const <MemoryHit>[]
          : List<MemoryHit>.unmodifiable(
              (await memoryRetriever!.retrieve(
                query: task.userRequest,
                workspaceId: workspaceId,
              )).memories,
            );
      if (actions == null) {
        approvedUnderstanding = await _confirmUnderstanding(
          task: task,
          registry: registry,
          environment: environment,
          conversationContext: conversationContext,
          relevantMemories: relevantMemories,
          onUnderstandingConfirmation: onUnderstandingConfirmation,
        );
      }
      if (_cancellationManager.isRequested) {
        return await _cancelTask(
          task.id,
          attempt,
          stepsUsed: stepsUsed,
          understanding: approvedUnderstanding,
        );
      }
      if (actions == null && approvedUnderstanding == null) {
        return await _failTask(
          task.id,
          attempt,
          'Understanding was not approved within $maxUnderstandingRevisions revisions',
        );
      }

      await taskRepository.markRunning(task.id, onlyIfActive: true);
      await eventRepository.append(
        taskId: task.id,
        attemptNumber: attempt,
        eventType: AgentEventType.taskStarted,
        description: actions == null
            ? 'Task execution started after understanding approval.'
            : 'Task execution started.',
        status: AgentEventStatus.running,
        metadataJson: actions == null || actions.introduction.isEmpty
            ? null
            : jsonEncode({
                AgentEventMetadata.introduction: actions.introduction,
              }),
      );

      final permissionMode = await settingsRepository.getPermissionPromptMode();
      final taskApprovedTools = <String>{};
      final policy = _policyForMode(
        permissionMode,
        taskApprovedTools: taskApprovedTools,
      );
      final executor = ToolExecutor(registry: registry, policy: policy);

      return await _executeLoop(
        task: task,
        registry: registry,
        attempt: attempt,
        approvedUnderstanding: approvedUnderstanding,
        actions: actions,
        firstStep: firstStep,
        fileSystem: fileSystem,
        snapshots: snapshots,
        filesystemActions: filesystemActions,
        environment: environment,
        conversationContext: conversationContext,
        relevantMemories: relevantMemories,
        policy: policy,
        executor: executor,
        taskApprovedTools: taskApprovedTools,
        onPermissionRequest: onPermissionRequest,
        onPermissionDecision: onPermissionDecision,
        onStepStarted: (step) => stepsUsed = step,
      );
    } on TaskCancelledSignal {
      if (createdTaskId != null) {
        return await _cancelTask(
          createdTaskId,
          attempt,
          stepsUsed: stepsUsed,
          understanding: approvedUnderstanding,
        );
      }
      rethrow;
    } on InferenceFailureException catch (error) {
      if (createdTaskId == null || _completionCommitted) rethrow;
      return await _failTask(
        createdTaskId,
        attempt,
        error.userMessage,
        stepsUsed: stepsUsed,
        understanding: approvedUnderstanding,
      );
    } on InferenceCoordinatorBusyException catch (error) {
      if (createdTaskId == null || _completionCommitted) rethrow;
      return await _failTask(
        createdTaskId,
        attempt,
        inferenceFailureMessage(classifyInferenceFailure(error)),
        stepsUsed: stepsUsed,
        understanding: approvedUnderstanding,
      );
    } on InferenceEngineException catch (error) {
      if (createdTaskId == null || _completionCommitted) rethrow;
      return await _failTask(
        createdTaskId,
        attempt,
        inferenceFailureMessage(classifyInferenceFailure(error)),
        stepsUsed: stepsUsed,
        understanding: approvedUnderstanding,
      );
    } on _PermissionRequestFailure catch (_) {
      if (createdTaskId == null || _completionCommitted) rethrow;
      return await _failTask(
        createdTaskId,
        attempt,
        _PermissionRequestFailure.userMessage,
        stepsUsed: stepsUsed,
        understanding: approvedUnderstanding,
      );
    } catch (error) {
      if (createdTaskId == null || _completionCommitted) rethrow;
      return await _failTask(
        createdTaskId,
        attempt,
        error.toString(),
        stepsUsed: stepsUsed,
        understanding: approvedUnderstanding,
      );
    } finally {
      _isBusy = false;
      _activeTaskId = null;
      _operation = null;
      _completionCommitted = false;
      _cancellationManager.reset();
    }
  }

  Future<UnderstandingProposal?> _confirmUnderstanding({
    required AgentTask task,
    required ToolRegistry registry,
    required ToolEnvironment environment,
    required List<String> conversationContext,
    required List<MemoryHit> relevantMemories,
    required UnderstandingConfirmationHandler onUnderstandingConfirmation,
  }) async {
    final corrections = <String>[];
    var revision = 0;
    var parseFailures = 0;
    String? parseErrorFeedback;

    while (revision < maxUnderstandingRevisions) {
      _throwIfCancelled();
      final promptResult = promptBuilder.buildUnderstandingPromptWithBudget(
        userRequest: task.userRequest,
        tools: registry.all,
        environment: environment,
        userCorrections: corrections,
        conversationContext: conversationContext,
        relevantMemories: relevantMemories,
        parseErrorFeedback: parseErrorFeedback,
        budget: inferenceBudget,
        currentView:
            navigationGateway?.currentView ?? const ApplicationViewContext(),
      );
      final prompt = promptResult.prompt;
      if (prompt == null) {
        throw const InferenceFailureException(
          InferenceFailureKind.contextLimit,
        );
      }
      final raw = await _generateText(task.id, prompt);
      _throwIfCancelled();

      final UnderstandingProposal proposal;
      try {
        proposal = AgentResponseParser.parseUnderstanding(raw);
        parseErrorFeedback = null;
        parseFailures = 0;
      } on AgentResponseParseException catch (error) {
        parseFailures++;
        if (parseFailures >= maxUnderstandingParseRetries) {
          throw AgentResponseParseException(
            'Understanding output remained invalid after '
            '$maxUnderstandingParseRetries attempts: ${error.message}',
          );
        }
        parseErrorFeedback = error.message;
        continue;
      }

      final decision = await _raceWithCancel(
        onUnderstandingConfirmation(proposal),
      );
      _throwIfCancelled();

      switch (decision.action) {
        case UnderstandingAction.approve:
          return proposal;
        case UnderstandingAction.cancel:
          _cancellationManager.cancel();
          return null;
        case UnderstandingAction.correct:
          corrections.add(decision.correction!);
          revision++;
      }
    }
    return null;
  }

  Future<AgentRunResult> _executeLoop({
    required AgentTask task,
    required ToolRegistry registry,
    required int attempt,
    required UnderstandingProposal? approvedUnderstanding,
    required ActionSession? actions,
    required AgentModelResponse? firstStep,
    required SandboxFileSystem? fileSystem,
    required FileSnapshotService? snapshots,
    required FilesystemActionJournal? filesystemActions,
    required ToolEnvironment environment,
    required List<String> conversationContext,
    required List<MemoryHit> relevantMemories,
    required ToolPermissionPolicy policy,
    required ToolExecutor executor,
    required Set<String> taskApprovedTools,
    required ToolPermissionHandler? onPermissionRequest,
    required ToolPermissionDecisionHandler? onPermissionDecision,
    required void Function(int step) onStepStarted,
  }) async {
    final observations = <AgentStepObservation>[];
    String? parseErrorFeedback;
    var wasAskedToFinish = false;

    for (var step = 1; step <= maxSteps; step++) {
      _throwIfCancelled();
      onStepStarted(step);
      final AgentModelResponse parsed;
      if (actions != null) {
        parsed =
            firstStep ??
            await _nextAction(
              actions,
              InferenceOperation(
                id: task.id,
                kind: InferenceOperationKind.agentTask,
              ),
              previous: observations.last,
            );
        firstStep = null;
        _throwIfCancelled();
        // The model may claim success anyway, so its text is not used here.
        if (parsed is FinalAnswerResponse && observations.last.isError) {
          return await _failTask(
            task.id,
            attempt,
            _unfinishedMessage(observations),
            stepsUsed: step,
          );
        }
      } else {
        final promptResult = promptBuilder.buildExecutionPromptWithBudget(
          userRequest: task.userRequest,
          approvedUnderstanding: approvedUnderstanding!,
          tools: registry.all,
          observations: observations,
          environment: environment,
          conversationContext: conversationContext,
          relevantMemories: relevantMemories,
          parseErrorFeedback: parseErrorFeedback,
          budget: inferenceBudget,
          currentView:
              navigationGateway?.currentView ?? const ApplicationViewContext(),
        );
        final prompt = promptResult.prompt;
        if (prompt == null) {
          throw const InferenceFailureException(
            InferenceFailureKind.contextLimit,
          );
        }
        final raw = await _generateText(task.id, prompt);
        _throwIfCancelled();

        try {
          parsed = AgentResponseParser.parseStep(raw);
          parseErrorFeedback = null;
        } on AgentResponseParseException catch (error) {
          parseErrorFeedback = error.message;
          continue;
        }
      }

      switch (parsed) {
        case FinalAnswerResponse(:final answer):
          if (observations.isEmpty || observations.last.isError) {
            // One reminder is enough: a model that still has no result would
            // repeat its answer until the step limit.
            if (wasAskedToFinish) {
              return await _failTask(
                task.id,
                attempt,
                _unfinishedMessage(observations),
                stepsUsed: step,
                understanding: approvedUnderstanding,
              );
            }
            wasAskedToFinish = true;
            parseErrorFeedback =
                'No successful tool observation supports completion. '
                'Perform an available action and verify its result, or report '
                'that the task could not be completed.';
            continue;
          }
          _throwIfCancelled();
          return await _completeTask(
            task.id,
            attempt,
            answer,
            stepsUsed: step,
            understanding: approvedUnderstanding,
          );
        case ToolCallResponse():
          final observation = await _executeToolStep(
            task: task,
            registry: registry,
            attempt: attempt,
            call: parsed,
            fileSystem: fileSystem,
            snapshots: snapshots,
            filesystemActions: filesystemActions,
            policy: policy,
            executor: executor,
            taskApprovedTools: taskApprovedTools,
            onPermissionRequest: onPermissionRequest,
            onPermissionDecision: onPermissionDecision,
          );
          observations.add(observation);
          _throwIfCancelled();
          if (observation.output['error_code'] ==
              ToolErrorCode.permissionDenied) {
            // The user's choice was carried out, so this is not a failure. It
            // is not a cancellation either: that would undo earlier steps.
            return await _completeTask(
              task.id,
              attempt,
              "Okay, I won't do that.",
              stepsUsed: step,
              understanding: approvedUnderstanding,
            );
          }
      }
    }

    final failureDetails = observations.isEmpty || observations.last.isError
        ? _unfinishedMessage(observations)
        : 'Execution limit reached ($maxSteps steps) without a final answer';
    return _failTask(
      task.id,
      attempt,
      failureDetails,
      stepsUsed: maxSteps,
      understanding: approvedUnderstanding,
    );
  }

  /// Why a task without a successful last step is not finished, for the user.
  static String _unfinishedMessage(List<AgentStepObservation> observations) =>
      observations.isEmpty
      ? 'Nothing was done: the assistant did not take any action.'
      : 'The last step did not work, so this is not finished.';

  Future<AgentStepObservation> _executeToolStep({
    required AgentTask task,
    required ToolRegistry registry,
    required int attempt,
    required ToolCallResponse call,
    required SandboxFileSystem? fileSystem,
    required FileSnapshotService? snapshots,
    required FilesystemActionJournal? filesystemActions,
    required ToolPermissionPolicy policy,
    required ToolExecutor executor,
    required Set<String> taskApprovedTools,
    required ToolPermissionHandler? onPermissionRequest,
    required ToolPermissionDecisionHandler? onPermissionDecision,
  }) async {
    _throwIfCancelled();
    final toolCallId = _uuid.v4();
    final tool = registry.find(call.toolName);
    final safeToolName = sanitizeToolNameForMessage(call.toolName);
    final risk = tool?.risk ?? 'unknown';
    final startedAt = DateTime.now();

    await toolCallDao.insertToolCall(
      AgentToolCallsCompanion.insert(
        id: toolCallId,
        taskId: task.id,
        toolName: safeToolName,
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
      description: 'Running $safeToolName',
      status: AgentEventStatus.running,
      toolCallId: toolCallId,
      startedAt: startedAt,
    );

    var approvalState = ApprovalState.notRequired;

    Future<AgentStepObservation> recordFailure(
      Object error,
      StackTrace stackTrace,
    ) async {
      final outcome = toolOutcomeFromException(
        error,
        toolName: call.toolName,
        stackTrace: stackTrace,
      );
      _logToolDiagnostic(call.toolName, outcome.diagnostic);
      final cancelledAtSettlement = _cancellationManager.isTokenCancelled;
      final completedAt = DateTime.now();
      await toolCallDao.complete(
        toolCallId,
        resultJson: jsonEncode(outcome.toAuditJson()),
        errorDetails: outcome.userMessage,
        completedAt: completedAt,
      );
      final cancellationObservedAtPersistenceCheckpoint =
          _cancellationManager.isTokenCancelled;
      await eventRepository.append(
        taskId: task.id,
        attemptNumber: attempt,
        eventType: AgentEventType.toolFinished,
        description: '$safeToolName failed: ${outcome.userMessage}',
        status: AgentEventStatus.failed,
        toolCallId: toolCallId,
        metadataJson: _toolOutcomeMetadata(
          outcome: AgentEventMetadata.failed,
          cancelledAtSettlement: cancelledAtSettlement,
          cancellationObservedAtPersistenceCheckpoint:
              cancellationObservedAtPersistenceCheckpoint,
        ),
        completedAt: completedAt,
      );
      return AgentStepObservation(
        toolName: safeToolName,
        arguments: call.arguments,
        output: outcome.toModelObservation(),
        isError: true,
      );
    }

    try {
      if (tool != null) {
        final validationErrors = ToolArgumentValidator.validate(
          call.arguments,
          tool.parameterSchema,
        );
        if (validationErrors.isEmpty) {
          final decision = policy.evaluate(
            risk: tool.risk,
            toolName: tool.name,
          );
          if (decision.state == ApprovalState.pending) {
            approvalState = ApprovalState.pending;
            approvalState = await _requestToolPermission(
              task: task,
              attempt: attempt,
              toolCallId: toolCallId,
              tool: tool,
              arguments: call.arguments,
              reason: decision.reason,
              taskApprovedTools: taskApprovedTools,
              onPermissionRequest: onPermissionRequest,
              onPermissionDecision: onPermissionDecision,
            );
          } else {
            approvalState = decision.state;
          }
        }
      }

      _throwIfCancelled();
      await toolCallDao.setApprovalState(toolCallId, approvalState);
      _throwIfCancelled();

      final result = await executor.execute(
        toolName: call.toolName,
        arguments: call.arguments,
        context: ToolContext(
          fileSystem: fileSystem,
          snapshots: snapshots,
          filesystemActions: filesystemActions,
          taskId: task.id,
          workspaceId: task.workspaceId,
          toolCallId: toolCallId,
          cancellation: _cancellationManager.activeCancellation,
        ),
        approvalState: approvalState,
      );
      final cancelledAtSettlement = _cancellationManager.isTokenCancelled;
      final completedAt = DateTime.now();
      await toolCallDao.complete(
        toolCallId,
        resultJson: jsonEncode(result.toJson()),
        completedAt: completedAt,
      );
      final cancellationObservedAtPersistenceCheckpoint =
          _cancellationManager.isTokenCancelled;
      await eventRepository.append(
        taskId: task.id,
        attemptNumber: attempt,
        eventType: AgentEventType.toolFinished,
        description: '$safeToolName succeeded',
        status: AgentEventStatus.success,
        toolCallId: toolCallId,
        metadataJson: _toolOutcomeMetadata(
          outcome: AgentEventMetadata.completed,
          cancelledAtSettlement: cancelledAtSettlement,
          cancellationObservedAtPersistenceCheckpoint:
              cancellationObservedAtPersistenceCheckpoint,
        ),
        completedAt: completedAt,
      );
      return AgentStepObservation(
        toolName: safeToolName,
        arguments: call.arguments,
        output: result.toJson(),
        isError: false,
      );
    } on TaskCancelledSignal {
      final cancelledAt = DateTime.now();
      final resolvedApprovalState = approvalState == ApprovalState.pending
          ? ApprovalState.denied
          : approvalState;
      await toolCallDao.setApprovalState(toolCallId, resolvedApprovalState);
      await toolCallDao.complete(
        toolCallId,
        errorDetails: 'Cancelled before tool execution',
        completedAt: cancelledAt,
      );
      await eventRepository.append(
        taskId: task.id,
        attemptNumber: attempt,
        eventType: AgentEventType.toolFinished,
        description: '$safeToolName cancelled',
        status: AgentEventStatus.cancelled,
        toolCallId: toolCallId,
        completedAt: cancelledAt,
      );
      rethrow;
    } on _PermissionRequestFailure catch (error) {
      if (kDebugMode) {
        debugPrint(
          'Permission request failed for $safeToolName: '
          '${_safeLogText(error.cause.toString(), rawToolName: call.toolName, safeToolName: safeToolName)}',
        );
      }
      final failedAt = DateTime.now();
      await toolCallDao.setApprovalState(toolCallId, ApprovalState.denied);
      await toolCallDao.complete(
        toolCallId,
        errorDetails: _PermissionRequestFailure.userMessage,
        completedAt: failedAt,
      );
      await eventRepository.append(
        taskId: task.id,
        attemptNumber: attempt,
        eventType: AgentEventType.toolFinished,
        description:
            '$safeToolName failed: ${_PermissionRequestFailure.userMessage}',
        status: AgentEventStatus.failed,
        toolCallId: toolCallId,
        completedAt: failedAt,
      );
      rethrow;
    } on ToolCancelledException catch (error, stackTrace) {
      // The current task's token, not the mirrored flag, decides whether this
      // is a real cancellation. A tool must not be able to cancel its task by
      // throwing on its own.
      if (!_cancellationManager.isTokenCancelled) {
        return recordFailure(error, stackTrace);
      }
      final cancelledAt = DateTime.now();
      final resolvedApprovalState = approvalState == ApprovalState.pending
          ? ApprovalState.denied
          : approvalState;
      await toolCallDao.setApprovalState(toolCallId, resolvedApprovalState);
      await toolCallDao.complete(
        toolCallId,
        errorDetails: 'Cancelled before the tool completed',
        completedAt: cancelledAt,
      );
      final cancellationObservedAtPersistenceCheckpoint =
          _cancellationManager.isTokenCancelled;
      await eventRepository.append(
        taskId: task.id,
        attemptNumber: attempt,
        eventType: AgentEventType.toolFinished,
        description: '$safeToolName cancelled',
        status: AgentEventStatus.cancelled,
        toolCallId: toolCallId,
        metadataJson: _toolOutcomeMetadata(
          outcome: AgentEventMetadata.cancelled,
          cancelledAtSettlement: true,
          cancellationObservedAtPersistenceCheckpoint:
              cancellationObservedAtPersistenceCheckpoint,
        ),
        completedAt: cancelledAt,
      );
      throw const TaskCancelledSignal();
    } on ToolException catch (error, stackTrace) {
      return recordFailure(error, stackTrace);
    }
  }

  Future<String> _requestToolPermission({
    required AgentTask task,
    required int attempt,
    required String toolCallId,
    required AgentTool tool,
    required Map<String, Object?> arguments,
    required String reason,
    required Set<String> taskApprovedTools,
    required ToolPermissionHandler? onPermissionRequest,
    required ToolPermissionDecisionHandler? onPermissionDecision,
  }) async {
    await taskRepository.markWaitingPermission(task.id, onlyIfActive: true);
    await eventRepository.append(
      taskId: task.id,
      attemptNumber: attempt,
      eventType: AgentEventType.permissionRequested,
      description: 'Permission requested for ${tool.name} (${tool.risk})',
      status: AgentEventStatus.running,
      toolCallId: toolCallId,
    );

    final ToolPermissionGrant grant;
    try {
      final request = ToolPermissionRequest(
        taskId: task.id,
        toolCallId: toolCallId,
        toolName: tool.name,
        risk: tool.risk,
        arguments: arguments,
        reason: reason,
        target: await _targetName(tool, arguments),
      );
      if (onPermissionDecision != null) {
        grant = await _raceWithCancel(onPermissionDecision(request));
      } else if (onPermissionRequest != null) {
        final granted = await _raceWithCancel(onPermissionRequest(request));
        grant = granted
            ? ToolPermissionGrant.allowOnce
            : ToolPermissionGrant.deny;
      } else {
        grant = ToolPermissionGrant.deny;
      }
    } on TaskCancelledSignal {
      await eventRepository.append(
        taskId: task.id,
        attemptNumber: attempt,
        eventType: AgentEventType.permissionResolved,
        description: '${tool.name} permission cancelled',
        status: AgentEventStatus.cancelled,
        toolCallId: toolCallId,
        completedAt: DateTime.now(),
      );
      rethrow;
    } catch (error) {
      await eventRepository.append(
        taskId: task.id,
        attemptNumber: attempt,
        eventType: AgentEventType.permissionResolved,
        description: '${tool.name} permission could not be resolved',
        status: AgentEventStatus.failed,
        toolCallId: toolCallId,
        completedAt: DateTime.now(),
      );
      throw _PermissionRequestFailure(error);
    }

    final granted = grant != ToolPermissionGrant.deny;
    final resolved = granted ? ApprovalState.approved : ApprovalState.denied;
    var resolvedDescription = '${tool.name} permission $resolved';
    if (grant == ToolPermissionGrant.allowForTask) {
      if (tool.risk == ToolRisk.external) {
        taskApprovedTools.addAll([
          for (final other in toolRegistry.all)
            if (other.risk == ToolRisk.external) other.name,
        ]);
        resolvedDescription = '${tool.name} permission approved (task scope)';
      } else {
        resolvedDescription =
            '${tool.name} permission approved (single call only; ${tool.risk} tools require per-call confirmation)';
      }
    }

    await eventRepository.append(
      taskId: task.id,
      attemptNumber: attempt,
      eventType: AgentEventType.permissionResolved,
      description: resolvedDescription,
      status: granted ? AgentEventStatus.success : AgentEventStatus.failed,
      toolCallId: toolCallId,
      completedAt: DateTime.now(),
    );
    await taskRepository.markRunning(task.id, onlyIfActive: true);
    _throwIfCancelled();
    return resolved;
  }

  /// Only makes the prompt clearer, so a failed lookup never blocks it.
  Future<String?> _targetName(
    AgentTool tool,
    Map<String, Object?> arguments,
  ) async {
    if (tool is! NamesTarget) return null;
    try {
      return await (tool as NamesTarget).targetName(arguments);
    } catch (_) {
      return null;
    }
  }

  /// Derives the runtime permission policy from the persisted permission mode
  /// and any per-task approvals granted during execution.
  ///
  /// `neverAsk` (Auto) auto-approves every risk level. The default mode runs
  /// work inside LatentSpace and asks before deleting, changing files, or going
  /// online.
  ToolPermissionPolicy _policyForMode(
    String mode, {
    Set<String> taskApprovedTools = const {},
  }) {
    switch (mode) {
      case PermissionPromptMode.neverAsk:
        return const ToolPermissionPolicy(
          autoApproveRiskLevels: ToolRisk.all,
          explicitApprovalRiskLevels: {},
        );
      case PermissionPromptMode.askDestructive:
      default:
        return ToolPermissionPolicy(
          autoApproveRiskLevels: const {ToolRisk.safe, ToolRisk.change},
          taskApprovedTools: taskApprovedTools,
        );
    }
  }

  ToolRegistry _toolRegistryFor(ToolEnvironment environment) {
    return toolRegistry.availableIn(environment);
  }

  Future<T> _raceWithCancel<T>(Future<T> future) {
    return _cancellationManager.raceWithCancel(future);
  }

  /// Decides the first step before any task exists.
  ///
  /// Returns a result when the model answered, was cancelled, or failed
  /// without running anything.
  Future<({AgentModelResponse? step, AgentRunResult? result})> _firstAction(
    ActionSession actions,
  ) async {
    AgentRunResult result(String status, {String? answer, String? error}) =>
        AgentRunResult(
          taskId: '',
          status: status,
          finalAnswer: answer,
          errorDetails: error,
        );
    try {
      final step = await _nextAction(
        actions,
        InferenceOperation(
          id: 'agent-start:${_uuid.v4()}',
          kind: InferenceOperationKind.agentTask,
        ),
      );
      _throwIfCancelled();
      return step is FinalAnswerResponse
          ? (
              step: null,
              result: result(AgentTaskStatus.completed, answer: step.answer),
            )
          : (step: step, result: null);
    } on TaskCancelledSignal {
      return (step: null, result: result(AgentTaskStatus.cancelled));
    } on InferenceFailureException catch (error) {
      return (
        step: null,
        result: result(AgentTaskStatus.failed, error: error.userMessage),
      );
    }
  }

  Future<AgentModelResponse> _nextAction(
    ActionSession actions,
    InferenceOperation operation, {
    AgentStepObservation? previous,
  }) => actions.next(
    (request, onEvent) => _generate(
      operation,
      () => inferenceCoordinator.generateTurn(
        operation: operation,
        request: request,
      ),
      onEvent,
    ),
    previous: previous,
  );

  Future<String> _generateText(String taskId, String prompt) async {
    final buffer = StringBuffer();
    final operation = InferenceOperation(
      id: taskId,
      kind: InferenceOperationKind.agentTask,
    );
    await _generate(
      operation,
      () => inferenceCoordinator.generate(operation: operation, prompt: prompt),
      buffer.write,
    );
    return buffer.toString();
  }

  /// Runs one generation with the task's timeout and cancellation.
  Future<void> _generate<T>(
    InferenceOperation operation,
    Stream<T> Function() start,
    void Function(T event) onEvent,
  ) async {
    _throwIfCancelled();
    _operation = operation;
    final timeout = generationTimeout;
    var timedOut = false;
    Timer? timer;
    try {
      if (timeout != null) {
        timer = Timer(timeout, () {
          timedOut = true;
          unawaited(inferenceCoordinator.cancel(operation));
        });
      }
      await for (final event in start()) {
        if (timedOut) {
          throw const InferenceFailureException(InferenceFailureKind.timeout);
        }
        if (_cancellationManager.isRequested) {
          throw const TaskCancelledSignal();
        }
        onEvent(event);
      }
      if (timedOut) {
        throw const InferenceFailureException(InferenceFailureKind.timeout);
      }
    } on InferenceCancelledException {
      if (timedOut) {
        throw const InferenceFailureException(InferenceFailureKind.timeout);
      }
      if (_cancellationManager.isRequested) {
        throw const TaskCancelledSignal();
      }
      rethrow;
    } on InferenceFailureException {
      rethrow;
    } on InferenceEngineException catch (error) {
      if (timedOut) {
        throw InferenceFailureException(
          InferenceFailureKind.timeout,
          cause: error,
        );
      }
      if (_cancellationManager.isRequested) {
        throw const TaskCancelledSignal();
      }
      throw InferenceFailureException(
        classifyInferenceFailure(error),
        cause: error,
      );
    } on InferenceCoordinatorBusyException catch (error) {
      throw InferenceFailureException(
        classifyInferenceFailure(error),
        cause: error,
      );
    } finally {
      timer?.cancel();
      _operation = null;
    }
  }

  void _throwIfCancelled() {
    _cancellationManager.throwIfCancelled();
  }

  /// Builds cancellation metadata for a `TOOL_FINISHED` event.
  ///
  /// Settlement is checked before persistence, so a cancellation that was
  /// already requested when the tool settled is never relabeled as a later
  /// one. The second label marks the checkpoint after persistence; it does not
  /// prove the cancellation happened while persistence was running.
  String? _toolOutcomeMetadata({
    required String outcome,
    required bool cancelledAtSettlement,
    required bool cancellationObservedAtPersistenceCheckpoint,
  }) {
    if (!cancelledAtSettlement &&
        !cancellationObservedAtPersistenceCheckpoint) {
      return null;
    }
    return jsonEncode({
      AgentEventMetadata.cancellation: cancelledAtSettlement
          ? AgentEventMetadata.observedAtToolSettlement
          : AgentEventMetadata.observedAtResultPersistenceCheckpoint,
      AgentEventMetadata.toolOutcome: outcome,
    });
  }

  /// Logs internal failure details for debugging.
  ///
  /// The diagnostic message and stack trace stay in the console; they are never
  /// persisted, shown to the user, or sent to the model. Logging is limited to
  /// debug builds so release output cannot expose them.
  void _logToolDiagnostic(String toolName, ToolDiagnostic? diagnostic) {
    if (diagnostic == null || !kDebugMode) return;
    final safeToolName = sanitizeToolNameForMessage(toolName);
    debugPrint(
      'Tool "$safeToolName" failed: '
      '${diagnostic.exceptionType}: '
      '${_safeLogText(diagnostic.message, rawToolName: toolName, safeToolName: safeToolName)}',
    );
    final stackTrace = diagnostic.stackTrace;
    if (stackTrace != null) {
      debugPrint(stackTrace.toString());
    }
  }

  /// Redacts a model-supplied tool name and flattens control characters so one
  /// diagnostic stays on one log line.
  String _safeLogText(
    String text, {
    required String rawToolName,
    required String safeToolName,
  }) {
    final redacted = rawToolName.isEmpty
        ? text
        : text.replaceAll(rawToolName, safeToolName);
    return redacted.replaceAll(RegExp(r'[\r\n\t]+'), ' ');
  }

  Future<AgentRunResult> _cancelTask(
    String taskId,
    int attempt, {
    int stepsUsed = 0,
    UnderstandingProposal? understanding,
  }) async {
    final now = DateTime.now();
    final didCancel = await taskRepository.markCancelled(
      taskId,
      completedAt: now,
      onlyIfActive: true,
    );
    if (!didCancel) {
      final persisted = await taskRepository.findById(taskId);
      if (persisted?.status == AgentTaskStatus.completed) {
        _completionCommitted = true;
        await _appendTerminalEventIfAbsent(
          taskId: taskId,
          attemptNumber: attempt,
          eventType: AgentEventType.taskCompleted,
          description: 'Task completed.',
          status: AgentEventStatus.success,
          completedAt: persisted?.completedAt ?? now,
        );
        return AgentRunResult(
          taskId: taskId,
          status: AgentTaskStatus.completed,
          finalAnswer: persisted?.resultPayload,
          stepsUsed: stepsUsed,
          understanding: understanding,
        );
      }
      if (persisted?.status == AgentTaskStatus.cancelled) {
        await _appendTerminalEventIfAbsent(
          taskId: taskId,
          attemptNumber: attempt,
          eventType: AgentEventType.taskCancelled,
          description: 'Task was cancelled.',
          status: AgentEventStatus.cancelled,
          completedAt: persisted?.completedAt ?? now,
        );
        return AgentRunResult(
          taskId: taskId,
          status: AgentTaskStatus.cancelled,
          stepsUsed: stepsUsed,
        );
      }
      throw StateError(
        'Failed to mark task $taskId as cancelled '
        '(status: ${persisted?.status})',
      );
    }
    await _appendTerminalEventIfAbsent(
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
      stepsUsed: stepsUsed,
    );
  }

  Future<AgentRunResult> _completeTask(
    String taskId,
    int attempt,
    String answer, {
    required int stepsUsed,
    UnderstandingProposal? understanding,
  }) async {
    final now = DateTime.now();
    final didComplete = await _raceWithCancel(
      taskRepository.markCompleted(
        taskId,
        resultPayload: answer,
        completedAt: now,
        onlyIfActive: true,
      ),
    );
    if (!didComplete) {
      final persisted = await taskRepository.findById(taskId);
      if (persisted?.status == AgentTaskStatus.cancelled) {
        await _appendTerminalEventIfAbsent(
          taskId: taskId,
          attemptNumber: attempt,
          eventType: AgentEventType.taskCancelled,
          description: 'Task was cancelled.',
          status: AgentEventStatus.cancelled,
          completedAt: persisted?.completedAt ?? now,
        );
        return AgentRunResult(
          taskId: taskId,
          status: AgentTaskStatus.cancelled,
          stepsUsed: stepsUsed,
        );
      }
      if (persisted?.status == AgentTaskStatus.completed) {
        _completionCommitted = true;
        await _appendTerminalEventIfAbsent(
          taskId: taskId,
          attemptNumber: attempt,
          eventType: AgentEventType.taskCompleted,
          description: 'Task completed.',
          status: AgentEventStatus.success,
          completedAt: persisted?.completedAt ?? now,
        );
        return AgentRunResult(
          taskId: taskId,
          status: AgentTaskStatus.completed,
          finalAnswer: persisted?.resultPayload ?? answer,
          stepsUsed: stepsUsed,
          understanding: understanding,
        );
      }
      _throwIfCancelled();
      throw StateError(
        'Failed to mark task $taskId as completed '
        '(status: ${persisted?.status})',
      );
    }
    _completionCommitted = true;
    await _appendTerminalEventIfAbsent(
      taskId: taskId,
      attemptNumber: attempt,
      eventType: AgentEventType.taskCompleted,
      description: 'Task completed.',
      status: AgentEventStatus.success,
      completedAt: now,
    );
    return AgentRunResult(
      taskId: taskId,
      status: AgentTaskStatus.completed,
      finalAnswer: answer,
      stepsUsed: stepsUsed,
      understanding: understanding,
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
    final didFail = await taskRepository.markFailed(
      taskId,
      errorDetails: errorDetails,
      completedAt: now,
      onlyIfActive: true,
    );
    if (didFail) {
      await _appendTerminalEventIfAbsent(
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

    final persisted = await taskRepository.findById(taskId);
    if (persisted == null) {
      throw StateError(
        'Cannot fail missing task $taskId (original error: $errorDetails)',
      );
    }
    if (persisted.status == AgentTaskStatus.completed) {
      _completionCommitted = true;
      await _appendTerminalEventIfAbsent(
        taskId: taskId,
        attemptNumber: attempt,
        eventType: AgentEventType.taskCompleted,
        description: 'Task completed.',
        status: AgentEventStatus.success,
        completedAt: persisted.completedAt ?? now,
      );
      return AgentRunResult(
        taskId: taskId,
        status: AgentTaskStatus.completed,
        finalAnswer: persisted.resultPayload,
        stepsUsed: stepsUsed,
        understanding: understanding,
      );
    }
    if (persisted.status == AgentTaskStatus.cancelled) {
      await _appendTerminalEventIfAbsent(
        taskId: taskId,
        attemptNumber: attempt,
        eventType: AgentEventType.taskCancelled,
        description: 'Task was cancelled.',
        status: AgentEventStatus.cancelled,
        completedAt: persisted.completedAt ?? now,
      );
      return AgentRunResult(
        taskId: taskId,
        status: AgentTaskStatus.cancelled,
        stepsUsed: stepsUsed,
      );
    }
    return AgentRunResult(
      taskId: taskId,
      status: persisted.status,
      finalAnswer: persisted.resultPayload,
      errorDetails: persisted.errorDetails ?? errorDetails,
      stepsUsed: stepsUsed,
      understanding: understanding,
    );
  }

  Future<void> _appendTerminalEventIfAbsent({
    required String taskId,
    required int attemptNumber,
    required String eventType,
    required String description,
    required String status,
    required DateTime completedAt,
  }) {
    return eventRepository.appendIfAbsent(
      taskId: taskId,
      attemptNumber: attemptNumber,
      eventType: eventType,
      description: description,
      status: status,
      completedAt: completedAt,
    );
  }
}

/// Wraps an unexpected failure raised while obtaining tool permission so it is
/// not mistaken for a tool failure or a user cancellation.
class _PermissionRequestFailure implements Exception {
  const _PermissionRequestFailure(this.cause);

  static const userMessage = 'Permission request could not be completed';

  final Object cause;

  @override
  String toString() => 'Permission request failed: $cause';
}
