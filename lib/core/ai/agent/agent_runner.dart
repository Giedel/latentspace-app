import 'dart:async';
import 'dart:convert';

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
import 'agent_model_turn.dart';
import 'agent_prompt_builder.dart';
import 'agent_response.dart';
import 'agent_runner_models.dart';
import 'agent_status.dart';
import 'agent_task_ending.dart';
import 'agent_tool_step.dart';
import 'attached_text.dart';
import 'cancellation_manager.dart';
import 'gateway/action_session.dart';
import 'tools/agent_tool.dart';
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
  late final AgentModelTurn _model = AgentModelTurn(
    inference: inferenceCoordinator,
    cancellation: _cancellationManager,
    timeout: generationTimeout,
  );
  late final AgentToolStep _toolStep = AgentToolStep(
    taskRepository: taskRepository,
    eventRepository: eventRepository,
    toolCallDao: toolCallDao,
    toolRegistry: toolRegistry,
    cancellation: _cancellationManager,
    uuid: _uuid,
  );
  late final AgentTaskEnding _ending = AgentTaskEnding(
    taskRepository: taskRepository,
    eventRepository: eventRepository,
    cancellation: _cancellationManager,
  );

  bool get isRunning => _isBusy || _activeTaskId != null;
  String? get activeTaskId => _activeTaskId;

  /// Requests cancellation of the currently active task, if any.
  ///
  /// Unblocks pending understanding/permission/completion operations
  /// immediately and forwards cancellation to [inferenceEngine] when generation
  /// is active. Once completion has been committed, cancellation is a no-op.
  Future<void> cancelActiveTask({String? expectedTaskId}) async {
    if (expectedTaskId != null && expectedTaskId != _activeTaskId) return;
    if ((!_isBusy && _activeTaskId == null) || _ending.isCompleted) return;
    _cancellationManager.cancel();
    await _model.cancel();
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
    AttachedText? attachment,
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
    _ending.isCompleted = false;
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
          attachment: attachment,
          onUnderstandingConfirmation: onUnderstandingConfirmation,
        );
      }
      if (_cancellationManager.isRequested) {
        return await _ending.cancel(
          task.id,
          attempt,
          stepsUsed: stepsUsed,
          understanding: approvedUnderstanding,
        );
      }
      if (actions == null && approvedUnderstanding == null) {
        return await _ending.fail(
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

      return await _executeLoop(
        AgentToolRun(
          task: task,
          attempt: attempt,
          registry: registry,
          policy: policy,
          executor: ToolExecutor(registry: registry, policy: policy),
          taskApprovedTools: taskApprovedTools,
          fileSystem: fileSystem,
          snapshots: snapshots,
          filesystemActions: filesystemActions,
          onPermissionRequest: onPermissionRequest,
          onPermissionDecision: onPermissionDecision,
        ),
        approvedUnderstanding: approvedUnderstanding,
        actions: actions,
        firstStep: firstStep,
        environment: environment,
        conversationContext: conversationContext,
        relevantMemories: relevantMemories,
        attachment: attachment,
        onStepStarted: (step) => stepsUsed = step,
      );
    } on TaskCancelledSignal {
      if (createdTaskId != null) {
        return await _ending.cancel(
          createdTaskId,
          attempt,
          stepsUsed: stepsUsed,
          understanding: approvedUnderstanding,
        );
      }
      rethrow;
    } on InferenceFailureException catch (error) {
      if (createdTaskId == null || _ending.isCompleted) rethrow;
      return await _ending.fail(
        createdTaskId,
        attempt,
        error.userMessage,
        stepsUsed: stepsUsed,
        understanding: approvedUnderstanding,
      );
    } on InferenceCoordinatorBusyException catch (error) {
      if (createdTaskId == null || _ending.isCompleted) rethrow;
      return await _ending.fail(
        createdTaskId,
        attempt,
        inferenceFailureMessage(classifyInferenceFailure(error)),
        stepsUsed: stepsUsed,
        understanding: approvedUnderstanding,
      );
    } on InferenceEngineException catch (error) {
      if (createdTaskId == null || _ending.isCompleted) rethrow;
      return await _ending.fail(
        createdTaskId,
        attempt,
        inferenceFailureMessage(classifyInferenceFailure(error)),
        stepsUsed: stepsUsed,
        understanding: approvedUnderstanding,
      );
    } on PermissionRequestFailure catch (_) {
      if (createdTaskId == null || _ending.isCompleted) rethrow;
      return await _ending.fail(
        createdTaskId,
        attempt,
        PermissionRequestFailure.userMessage,
        stepsUsed: stepsUsed,
        understanding: approvedUnderstanding,
      );
    } catch (error) {
      if (createdTaskId == null || _ending.isCompleted) rethrow;
      return await _ending.fail(
        createdTaskId,
        attempt,
        error.toString(),
        stepsUsed: stepsUsed,
        understanding: approvedUnderstanding,
      );
    } finally {
      _isBusy = false;
      _activeTaskId = null;
      _ending.isCompleted = false;
      _cancellationManager.reset();
    }
  }

  Future<UnderstandingProposal?> _confirmUnderstanding({
    required AgentTask task,
    required ToolRegistry registry,
    required ToolEnvironment environment,
    required List<String> conversationContext,
    required List<MemoryHit> relevantMemories,
    required AttachedText? attachment,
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
        attachment: attachment,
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
      final raw = await _model.generateText(task.id, prompt);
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

  Future<AgentRunResult> _executeLoop(
    AgentToolRun run, {
    required UnderstandingProposal? approvedUnderstanding,
    required ActionSession? actions,
    required AgentModelResponse? firstStep,
    required ToolEnvironment environment,
    required List<String> conversationContext,
    required List<MemoryHit> relevantMemories,
    required AttachedText? attachment,
    required void Function(int step) onStepStarted,
  }) async {
    final task = run.task;
    final attempt = run.attempt;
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
            await _model.nextAction(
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
          return await _ending.fail(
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
          tools: run.registry.all,
          observations: observations,
          environment: environment,
          conversationContext: conversationContext,
          relevantMemories: relevantMemories,
          attachment: attachment,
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
        final raw = await _model.generateText(task.id, prompt);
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
              return await _ending.fail(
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
          return await _ending.complete(
            task.id,
            attempt,
            answer,
            stepsUsed: step,
            understanding: approvedUnderstanding,
          );
        case ToolCallResponse():
          final observation = await _toolStep.run(run, parsed);
          observations.add(observation);
          _throwIfCancelled();
          if (observation.output['error_code'] ==
              ToolErrorCode.permissionDenied) {
            // The user's choice was carried out, so this is not a failure. It
            // is not a cancellation either: that would undo earlier steps.
            return await _ending.complete(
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
    return _ending.fail(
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
      final step = await _model.nextAction(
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

  void _throwIfCancelled() {
    _cancellationManager.throwIfCancelled();
  }
}
