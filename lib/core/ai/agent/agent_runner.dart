import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:uuid/uuid.dart';

import '../../database/app_database.dart';
import '../../database/daos/agent_tool_call_dao.dart';
import '../../database/repositories/agent_event_repository.dart';
import '../../database/repositories/agent_task_repository.dart';
import '../../database/repositories/settings_repository.dart';
import '../../filesystem/file_snapshot_service.dart';
import '../../filesystem/filesystem_action_journal.dart';
import '../../filesystem/sandbox_file_system.dart';
import '../runtime/inference_coordinator.dart';
import '../runtime/inference_failure.dart';
import '../runtime/interfaces/inference_engine.dart';
import '../runtime/interfaces/inference_turn.dart';
import 'agent_conversation.dart';
import 'agent_limits.dart';
import 'agent_model_turn.dart';
import 'agent_response.dart';
import 'agent_runner_models.dart';
import 'agent_status.dart';
import 'agent_task_ending.dart';
import 'agent_tool_step.dart';
import 'cancellation_manager.dart';
import 'gateway/action_directory.dart';
import 'gateway/action_gateway.dart';
import 'task_evidence.dart';
import 'tools/agent_tool.dart';
import 'tools/tool_executor.dart';
import 'tools/tool_outcome.dart';
import 'tools/tool_permissions.dart';
import 'tools/tool_registry.dart';

/// Runs one user request at a time: the only loop that asks the model for
/// another turn and runs what it asks for, within [limits].
class AgentRunner {
  AgentRunner({
    InferenceCoordinator? inferenceCoordinator,
    InferenceEngine? inferenceEngine,
    required this.toolRegistry,
    required this.taskRepository,
    required this.eventRepository,
    required this.toolCallDao,
    required this.settingsRepository,
    this.limits = const AgentLimits(),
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
  }

  final InferenceCoordinator inferenceCoordinator;
  final ToolRegistry toolRegistry;
  final AgentTaskRepository taskRepository;
  final AgentEventRepository eventRepository;
  final AgentToolCallDao toolCallDao;
  final SettingsRepository settingsRepository;
  final AgentLimits limits;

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
    toolCallDao: toolCallDao,
    behaviorOf: (name) => toolRegistry.find(name)?.behavior,
    cancellation: _cancellationManager,
  );

  bool get isRunning => _isBusy || _activeTaskId != null;
  String? get activeTaskId => _activeTaskId;

  /// Requests cancellation of the currently active task, if any.
  ///
  /// Unblocks pending permission and completion operations
  /// immediately and forwards cancellation to [inferenceEngine] when generation
  /// is active. Once completion has been committed, cancellation is a no-op.
  Future<void> cancelActiveTask({String? expectedTaskId}) async {
    if (expectedTaskId != null && expectedTaskId != _activeTaskId) return;
    if ((!_isBusy && _activeTaskId == null) || _ending.isCompleted) return;
    _cancellationManager.cancel();
    await _model.cancel();
  }

  /// Runs [conversation] from its first turn until the model answers or a limit
  /// is reached.
  ///
  /// The task is only created once the model calls a function, or opens an area
  /// to change something. Until then the result has an empty task id, so a plain
  /// answer leaves no record.
  ///
  /// At a limit the result is failed, with what the assistant said last.
  ///
  /// Throws [AgentRunnerBusyException] if another request is running, or if a
  /// task is needed while another one is still active in storage.
  Future<AgentRunResult> runTask({
    required String userRequest,
    String? workspaceId,
    String? workspaceLabel,
    String? conversationId,
    String? title,
    String? userMessageId,
    String? assistantMessageId,
    required AgentConversation conversation,
    SandboxFileSystem? fileSystem,
    FileSnapshotService? snapshots,
    FilesystemActionJournal? filesystemActions,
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

    AgentTask? task;

    // Creates the task when there is something to record.
    Future<AgentToolRun> start() async {
      final existingActive = await taskRepository.findActiveTask();
      if (existingActive != null) {
        throw AgentRunnerBusyException(
          'Another active task exists in storage (${existingActive.id})',
        );
      }
      final created = task = await taskRepository.create(
        userRequest: userRequest,
        workspaceId: workspaceId,
        workspaceLabel: workspaceLabel,
        conversationId: conversationId,
        title: title,
        userMessageId: userMessageId,
        assistantMessageId: assistantMessageId,
      );
      _activeTaskId = created.id;
      // Optional, backward-compatible hook so callers (e.g. the C3 session
      // controller) can subscribe to persisted progress immediately. It only
      // exposes the task id and never touches execution or permission flow.
      onTaskCreated?.call(created.id);
      _throwIfCancelled();

      await taskRepository.markRunning(created.id);
      await eventRepository.append(
        taskId: created.id,
        attemptNumber: created.attemptCount,
        eventType: AgentEventType.taskStarted,
        description: 'Task execution started.',
        status: AgentEventStatus.running,
        metadataJson: conversation.introduction.isEmpty
            ? null
            : jsonEncode({
                AgentEventMetadata.introduction: conversation.introduction,
              }),
      );

      final registry = toolRegistry.availableIn(
        ToolEnvironment(
          capabilities: {if (fileSystem != null) ToolCapability.fileSystem},
        ),
      );
      final taskApprovedTools = <String>{};
      final policy = _policyForMode(
        await settingsRepository.getPermissionPromptMode(),
        taskApprovedTools: taskApprovedTools,
      );
      return AgentToolRun(
        task: created,
        attempt: created.attemptCount,
        registry: registry,
        policy: policy,
        executor: ToolExecutor(registry: registry, policy: policy),
        taskApprovedTools: taskApprovedTools,
        fileSystem: fileSystem,
        snapshots: snapshots,
        filesystemActions: filesystemActions,
        onPermissionRequest: onPermissionRequest,
        onPermissionDecision: onPermissionDecision,
      );
    }

    Future<AgentRunResult> fail(String message, {String? answer}) async {
      final started = task;
      return started == null
          ? AgentRunResult(
              taskId: '',
              status: AgentTaskStatus.failed,
              finalAnswer: answer,
              errorDetails: message,
            )
          : _ending.fail(
              started.id,
              started.attemptCount,
              message,
              stepsUsed: conversation.turns,
              answer: answer,
            );
    }

    try {
      final end = await _converse(conversation, start);
      final started = task;
      if (end.limit case final limit?) {
        return await fail(limit.reason, answer: end.answer);
      }
      return started == null
          ? AgentRunResult(
              taskId: '',
              status: AgentTaskStatus.completed,
              finalAnswer: end.answer,
            )
          : await _ending.complete(
              started.id,
              started.attemptCount,
              end.answer!,
              stepsUsed: conversation.turns,
            );
    } on TaskCancelledSignal {
      final started = task;
      if (started == null) {
        return const AgentRunResult(
          taskId: '',
          status: AgentTaskStatus.cancelled,
        );
      }
      return await _ending.cancel(
        started.id,
        started.attemptCount,
        stepsUsed: conversation.turns,
      );
    } on InferenceFailureException catch (error) {
      if (_ending.isCompleted) rethrow;
      return await fail(error.userMessage);
    } on PermissionRequestFailure catch (_) {
      if (task == null || _ending.isCompleted) rethrow;
      return await fail(PermissionRequestFailure.userMessage);
    } catch (error) {
      if (task == null || _ending.isCompleted) rethrow;
      final isInference =
          error is InferenceCoordinatorBusyException ||
          error is InferenceEngineException;
      return await fail(
        isInference
            ? inferenceFailureMessage(classifyInferenceFailure(error))
            : error.toString(),
      );
    } finally {
      _isBusy = false;
      _activeTaskId = null;
      _ending.isCompleted = false;
      _cancellationManager.reset();
    }
  }

  /// The agent loop. [start] is called once, when there is something to record.
  ///
  /// A limit counts as reached only when the model wants to go on, so an answer
  /// in the last allowed turn still finishes the request.
  Future<({String? answer, AgentLimit? limit})> _converse(
    AgentConversation conversation,
    Future<AgentToolRun> Function() start,
  ) async {
    AgentToolRun? run;
    var actions = 0;
    var turnsWithoutProgress = 0;

    Future<({String? answer, AgentLimit? limit})> stopAt(
      AgentLimit limit,
    ) async => (answer: await _lastWords(conversation, run), limit: limit);

    while (true) {
      if (conversation.nextCall != null) {
        var hasProgress = false;
        for (
          var call = conversation.nextCall;
          call != null;
          call = conversation.nextCall
        ) {
          _throwIfCancelled();
          final activity = ActionGateway.activityOf(call);
          conversation.onActivity?.call(call.name, activity);
          final decision = await conversation.gateway.decide(
            call,
            isShortened: conversation.isShortened,
          );
          switch (decision) {
            case GatewayReply(
              :final response,
              :final outcome,
              :final opened,
              :final restoresText,
            ):
              final startsTask =
                  outcome != null ||
                  opened != null && opened.action != DomainAction.read;
              if (startsTask) run ??= await start();
              if (run != null) {
                await _recordReply(run, call, decision, activity);
              }
              conversation.answer(response);
              hasProgress = hasProgress || restoresText;
            case ActionRequested(
              :final toolName,
              :final arguments,
              :final isIncomplete,
              :final asked,
              :final checksFirst,
            ):
              if (actions >= limits.actions) {
                return stopAt(AgentLimit.actions);
              }
              _throwIfCancelled();
              final outcome = await _toolStep.run(
                run ??= await start(),
                ToolCallResponse(
                  toolName: toolName,
                  arguments: arguments,
                  activity: activity,
                  isIncomplete: isIncomplete,
                  asked: jsonEncode(asked) == jsonEncode(arguments)
                      ? null
                      : asked,
                  checksFirst: checksFirst,
                ),
              );
              _throwIfCancelled();
              conversation.answer(conversation.gateway.record(outcome));
              if (!outcome.isDenied) {
                actions++;
                hasProgress = true;
              }
          }
        }
        turnsWithoutProgress = hasProgress ? 0 : turnsWithoutProgress + 1;
      }
      if (turnsWithoutProgress >= limits.turnsWithoutProgress) {
        return stopAt(AgentLimit.turnsWithoutProgress);
      }
      if (conversation.turns >= limits.modelTurns) {
        return stopAt(AgentLimit.modelTurns);
      }

      _throwIfCancelled();
      final reply = await _model.run(
        _operation(run),
        conversation.nextTurn(),
        onText: conversation.showText,
      );
      _throwIfCancelled();
      final answer = conversation.add(reply);
      if (answer != null) return (answer: answer, limit: null);
      conversation.gateway.startTurn();
    }
  }

  /// Lets the model say how far it got, without functions.
  ///
  /// Returns null when that fails too. The user then sees the plain reason.
  Future<String?> _lastWords(
    AgentConversation conversation,
    AgentToolRun? run,
  ) async {
    const notRun = {
      'status': 'not_executed',
      'error': 'The limit of this request was reached, so it was not done.',
    };
    for (
      var call = conversation.nextCall;
      call != null;
      call = conversation.nextCall
    ) {
      if (run != null && call.name != ActionDirectory.inspectDomain) {
        await _recordReply(
          run,
          call,
          const GatewayReply(notRun, outcome: ExecutionOutcome.notRun),
          ActionGateway.activityOf(call),
        );
      }
      conversation.answer(notRun);
    }
    _throwIfCancelled();
    final InferenceModelMessage reply;
    try {
      reply = await _model.run(
        _operation(run),
        conversation.nextTurn(isLast: true),
        onText: conversation.showText,
      );
    } on TaskCancelledSignal {
      rethrow;
    } catch (error) {
      _throwIfCancelled();
      debugPrint('The last turn of a request failed: $error');
      return null;
    }
    _throwIfCancelled();
    return conversation.addLast(reply);
  }

  /// Stores what the model wanted: an area it opened, or a call that was
  /// refused.
  Future<void> _recordReply(
    AgentToolRun run,
    InferenceToolCall call,
    GatewayReply reply,
    String? activity,
  ) async {
    if (reply.opened case (:final area, :final action)) {
      final now = DateTime.now();
      await eventRepository.append(
        taskId: run.task.id,
        attemptNumber: run.attempt,
        eventType: AgentEventType.intentRecorded,
        description: 'Opened $area to ${action.name}.',
        status: AgentEventStatus.success,
        metadataJson: TaskEvidence.intentJson(area: area, action: action.name),
        startedAt: now,
        completedAt: now,
      );
    }
    final outcome = reply.outcome;
    if (outcome == null) return;
    await _toolStep.recordRefusal(
      run,
      ToolCallResponse(
        toolName: call.name,
        arguments: {...call.arguments}..remove(ActionGateway.activity),
        activity: activity,
      ),
      outcome: outcome,
      reason: '${reply.response['error'] ?? 'Its result was given again.'}',
      rejected: reply.rejected,
      offered: reply.offered,
    );
  }

  /// Turns before that belong to no stored task yet.
  InferenceOperation _operation(AgentToolRun? run) => run == null
      ? InferenceOperation(
          id: 'chat:${_uuid.v4()}',
          kind: InferenceOperationKind.chat,
        )
      : InferenceOperation(
          id: run.task.id,
          kind: InferenceOperationKind.agentTask,
        );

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

  void _throwIfCancelled() {
    _cancellationManager.throwIfCancelled();
  }
}
