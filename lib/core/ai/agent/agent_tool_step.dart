import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../database/app_database.dart';
import '../../database/daos/agent_tool_call_dao.dart';
import '../../database/repositories/agent_event_repository.dart';
import '../../database/repositories/agent_task_repository.dart';
import '../../filesystem/file_snapshot_service.dart';
import '../../filesystem/filesystem_action_journal.dart';
import '../../filesystem/sandbox_file_system.dart';
import 'agent_response.dart';
import 'agent_runner_models.dart';
import 'agent_status.dart';
import 'cancellation_manager.dart';
import 'tools/agent_tool.dart';
import 'tools/change_check.dart';
import 'tools/tool_arguments.dart';
import 'tools/tool_exceptions.dart';
import 'tools/tool_executor.dart';
import 'tools/tool_outcome.dart';
import 'tools/tool_permissions.dart';
import 'tools/tool_registry.dart';

/// What every tool step of one task shares.
class AgentToolRun {
  const AgentToolRun({
    required this.task,
    required this.attempt,
    required this.registry,
    required this.policy,
    required this.executor,
    required this.taskApprovedTools,
    required this.fileSystem,
    required this.snapshots,
    required this.filesystemActions,
    required this.onPermissionRequest,
    required this.onPermissionDecision,
  });

  final AgentTask task;
  final int attempt;
  final ToolRegistry registry;
  final ToolPermissionPolicy policy;
  final ToolExecutor executor;

  /// Read by [policy], so an approval for the whole task takes effect at once.
  final Set<String> taskApprovedTools;
  final SandboxFileSystem? fileSystem;
  final FileSnapshotService? snapshots;
  final FilesystemActionJournal? filesystemActions;
  final ToolPermissionHandler? onPermissionRequest;
  final ToolPermissionDecisionHandler? onPermissionDecision;
}

/// Runs one tool call: validation, permission, execution and audit.
class AgentToolStep {
  const AgentToolStep({
    required AgentTaskRepository taskRepository,
    required AgentEventRepository eventRepository,
    required this._toolCallDao,
    required ToolRegistry toolRegistry,
    required this._cancellation,
    required this._uuid,
  }) : _tasks = taskRepository,
       _events = eventRepository,
       _allTools = toolRegistry;

  final AgentTaskRepository _tasks;
  final AgentEventRepository _events;
  final AgentToolCallDao _toolCallDao;
  final ToolRegistry _allTools;
  final CancellationManager _cancellation;
  final Uuid _uuid;

  /// Returns what the model gets to see. Failures of the tool are observations
  /// too; only a cancellation or a [PermissionRequestFailure] is thrown.
  Future<AgentStepObservation> run(
    AgentToolRun run,
    ToolCallResponse call,
  ) async {
    final task = run.task;
    final attempt = run.attempt;
    _cancellation.throwIfCancelled();
    final toolCallId = _uuid.v4();
    final tool = run.registry.find(call.toolName);
    final safeToolName = sanitizeToolNameForMessage(call.toolName);
    final risk = tool?.risk ?? 'unknown';
    final startedAt = DateTime.now();

    await _toolCallDao.insertToolCall(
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
    await _events.append(
      taskId: task.id,
      attemptNumber: attempt,
      eventType: AgentEventType.toolStarted,
      description: 'Running $safeToolName',
      status: AgentEventStatus.running,
      toolCallId: toolCallId,
      metadataJson: call.activity == null
          ? null
          : jsonEncode({AgentEventMetadata.activity: call.activity}),
      startedAt: startedAt,
    );

    var approvalState = ApprovalState.notRequired;

    Future<AgentStepObservation> settle(SettledCall settled) async {
      _logToolDiagnostic(call.toolName, settled.diagnostic);
      final isCancelledNow = _cancellation.isTokenCancelled;
      final completedAt = DateTime.now();
      await _toolCallDao.complete(
        toolCallId,
        resultJson: jsonEncode(settled.toAuditJson()),
        errorDetails: settled.userMessage,
        completedAt: completedAt,
      );
      final isCancelledLater = _cancellation.isTokenCancelled;
      await _events.append(
        taskId: task.id,
        attemptNumber: attempt,
        eventType: AgentEventType.toolFinished,
        description: settled.isError
            ? '$safeToolName failed: ${settled.userMessage}'
            : '$safeToolName succeeded',
        status: settled.isError
            ? AgentEventStatus.failed
            : AgentEventStatus.success,
        toolCallId: toolCallId,
        metadataJson: _toolOutcomeMetadata(
          outcome: settled.isError
              ? AgentEventMetadata.failed
              : AgentEventMetadata.completed,
          cancelledAtSettlement: isCancelledNow,
          cancellationObservedAtPersistenceCheckpoint: isCancelledLater,
        ),
        completedAt: completedAt,
      );
      return AgentStepObservation(
        toolName: safeToolName,
        arguments: call.arguments,
        output: settled.toModelObservation(),
        outcome: settled.outcome,
      );
    }

    final context = ToolContext(
      fileSystem: run.fileSystem,
      snapshots: run.snapshots,
      filesystemActions: run.filesystemActions,
      taskId: task.id,
      workspaceId: task.workspaceId,
      toolCallId: toolCallId,
      cancellation: _cancellation.activeCancellation,
    );
    var hasStarted = false;
    Object? before;

    try {
      var mayRun = false;
      if (tool != null) {
        final validationErrors = ToolArgumentValidator.validate(
          call.arguments,
          tool.parameterSchema,
        );
        if (validationErrors.isEmpty) {
          final decision = run.policy.evaluate(
            risk: tool.risk,
            toolName: tool.name,
          );
          if (decision.state == ApprovalState.pending) {
            approvalState = ApprovalState.pending;
            approvalState = await _requestPermission(
              run,
              toolCallId: toolCallId,
              tool: tool,
              arguments: call.arguments,
              reason: decision.reason,
            );
          } else {
            approvalState = decision.state;
          }
          mayRun = approvalState != ApprovalState.denied;
        }
      }

      _cancellation.throwIfCancelled();
      await _toolCallDao.setApprovalState(toolCallId, approvalState);
      _cancellation.throwIfCancelled();

      if (tool case final ChecksChange check when mayRun) {
        before = await _readBefore(check, context, call.arguments);
        _cancellation.throwIfCancelled();
      }
      hasStarted = true;
      final result = await run.executor.execute(
        toolName: call.toolName,
        arguments: call.arguments,
        context: context,
        approvalState: approvalState,
      );
      return await settle(
        await _confirm(tool!, context, call, before: before, result: result),
      );
    } on TaskCancelledSignal {
      final cancelledAt = DateTime.now();
      final resolvedApprovalState = approvalState == ApprovalState.pending
          ? ApprovalState.denied
          : approvalState;
      await _toolCallDao.setApprovalState(toolCallId, resolvedApprovalState);
      await _toolCallDao.complete(
        toolCallId,
        resultJson: _outcomeJson(ExecutionOutcome.cancelled),
        errorDetails: 'Cancelled before tool execution',
        completedAt: cancelledAt,
      );
      await _events.append(
        taskId: task.id,
        attemptNumber: attempt,
        eventType: AgentEventType.toolFinished,
        description: '$safeToolName cancelled',
        status: AgentEventStatus.cancelled,
        toolCallId: toolCallId,
        completedAt: cancelledAt,
      );
      rethrow;
    } on PermissionRequestFailure catch (error) {
      if (kDebugMode) {
        debugPrint(
          'Permission request failed for $safeToolName: '
          '${_safeLogText(error.cause.toString(), rawToolName: call.toolName, safeToolName: safeToolName)}',
        );
      }
      final failedAt = DateTime.now();
      await _toolCallDao.setApprovalState(toolCallId, ApprovalState.denied);
      await _toolCallDao.complete(
        toolCallId,
        resultJson: _outcomeJson(ExecutionOutcome.notRun),
        errorDetails: PermissionRequestFailure.userMessage,
        completedAt: failedAt,
      );
      await _events.append(
        taskId: task.id,
        attemptNumber: attempt,
        eventType: AgentEventType.toolFinished,
        description:
            '$safeToolName failed: ${PermissionRequestFailure.userMessage}',
        status: AgentEventStatus.failed,
        toolCallId: toolCallId,
        completedAt: failedAt,
      );
      rethrow;
    } on ToolCancelledException catch (error, stackTrace) {
      // The current task's token, not the mirrored flag, decides whether this
      // is a real cancellation. A tool must not be able to cancel its task by
      // throwing on its own.
      if (!_cancellation.isTokenCancelled) {
        return settle(
          await _explain(
            error,
            stackTrace,
            hasStarted ? tool : null,
            context,
            call,
            before: before,
          ),
        );
      }
      final cancelledAt = DateTime.now();
      final resolvedApprovalState = approvalState == ApprovalState.pending
          ? ApprovalState.denied
          : approvalState;
      await _toolCallDao.setApprovalState(toolCallId, resolvedApprovalState);
      await _toolCallDao.complete(
        toolCallId,
        resultJson: _outcomeJson(ExecutionOutcome.cancelled),
        errorDetails: 'Cancelled before the tool completed',
        completedAt: cancelledAt,
      );
      final cancellationObservedAtPersistenceCheckpoint =
          _cancellation.isTokenCancelled;
      await _events.append(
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
      return settle(
        await _explain(
          error,
          stackTrace,
          hasStarted ? tool : null,
          context,
          call,
          before: before,
        ),
      );
    }
  }

  static String _outcomeJson(ExecutionOutcome outcome) => jsonEncode({
    SettledCall.auditKey: {'outcome': outcome.wire},
  });

  /// Stores a call that did not run, with [outcome] and what the model was told.
  Future<void> recordRefusal(
    AgentToolRun run,
    ToolCallResponse call, {
    required ExecutionOutcome outcome,
    required String reason,
  }) async {
    final now = DateTime.now();
    final toolCallId = _uuid.v4();
    final safeToolName = sanitizeToolNameForMessage(call.toolName);
    final refused = SettledCall.failure(
      outcome: outcome,
      modelMessage: reason,
      userMessage: '"$safeToolName" did not run.',
    );
    await _toolCallDao.insertToolCall(
      AgentToolCallsCompanion.insert(
        id: toolCallId,
        taskId: run.task.id,
        toolName: safeToolName,
        riskLevel: Value(run.registry.find(call.toolName)?.risk ?? 'unknown'),
        argumentsJson: jsonEncode(call.arguments),
        approvalState: Value(
          outcome == ExecutionOutcome.permissionDenied
              ? ApprovalState.denied
              : ApprovalState.notRequired,
        ),
        resultJson: Value(jsonEncode(refused.toAuditJson())),
        errorDetails: Value(refused.userMessage),
        startedAt: now,
        completedAt: Value(now),
      ),
    );
    await _events.append(
      taskId: run.task.id,
      attemptNumber: run.attempt,
      eventType: AgentEventType.toolFinished,
      description: '$safeToolName did not run',
      status: AgentEventStatus.failed,
      toolCallId: toolCallId,
      metadataJson: call.activity == null
          ? null
          : jsonEncode({AgentEventMetadata.activity: call.activity}),
      startedAt: now,
      completedAt: now,
    );
  }

  /// Nothing ran yet, so a failed read here changes nothing.
  Future<Object?> _readBefore(
    ChecksChange check,
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    try {
      return await check.stored(context, arguments);
    } on ToolException {
      rethrow;
    } catch (error) {
      throw ToolExecutionException('Reading the stored data failed: $error');
    }
  }

  /// A call that returned a result. Returning proves nothing by itself, so a
  /// change is compared with what is stored now.
  Future<SettledCall> _confirm(
    AgentTool tool,
    ToolContext context,
    ToolCallResponse call, {
    required Object? before,
    required ToolResult result,
  }) async {
    final operation = tool.behavior.operation;
    if (operation.isLookup) return SettledCall.success(result.data);
    // The page that opened is the result itself.
    if (!operation.isChange) {
      return SettledCall.success(
        result.data,
        confirmation: Confirmation.confirmed,
      );
    }
    var confirmation = Confirmation.unconfirmed;
    if (tool case final ChecksChange check) {
      try {
        final after = await check.stored(context, call.arguments);
        confirmation = switch (check.compare(
          call.arguments,
          before: before,
          after: after,
          result: result,
        )) {
          ChangeState.asRequested when !call.isIncomplete =>
            Confirmation.confirmed,
          ChangeState.asRequested ||
          ChangeState.partly => Confirmation.incomplete,
          ChangeState.other when before != after => Confirmation.incomplete,
          ChangeState.other => Confirmation.unconfirmed,
        };
      } catch (error, stackTrace) {
        _logCheckFailure(call.toolName, error, stackTrace);
      }
    }
    return SettledCall.success(result.data, confirmation: confirmation);
  }

  /// A call that ended with [error]. An error does not say whether something was
  /// saved, so the stored data is checked before anything may be repeated.
  ///
  /// [started] is null when the tool never ran.
  Future<SettledCall> _explain(
    ToolException error,
    StackTrace stackTrace,
    AgentTool? started,
    ToolContext context,
    ToolCallResponse call, {
    required Object? before,
  }) async {
    final nothingChanged = toolOutcomeFromException(
      error,
      toolName: call.toolName,
      stackTrace: stackTrace,
    );
    final isBeforeAnyWrite =
        error is ToolValidationException ||
        error is ToolPermissionException ||
        error is UnknownToolException;
    if (started == null ||
        !started.behavior.operation.isChange ||
        isBeforeAnyWrite) {
      return nothingChanged;
    }
    final unknown = unknownOutcome(
      error,
      toolName: call.toolName,
      stackTrace: stackTrace,
    );
    if (started is! ChecksChange) return unknown;
    final check = started as ChecksChange;
    try {
      final after = await check.stored(context, call.arguments);
      final state = check.compare(
        call.arguments,
        before: before,
        after: after,
        result: null,
      );
      final isComplete = state == ChangeState.asRequested && !call.isIncomplete;
      if (state == ChangeState.other) {
        if (before == after) return nothingChanged;
        // A changed record that is not as requested could be anyone's change. A
        // new one has the id of this call.
        if (before != null) return unknown;
      }
      _logToolDiagnostic(call.toolName, nothingChanged.diagnostic);
      return SettledCall.success(
        {
          'notice': isComplete
              ? 'It reported an error, but the stored data shows it was done.'
              : 'It reported an error. Only a part was saved. Look it up.',
        },
        confirmation: isComplete
            ? Confirmation.confirmed
            : Confirmation.incomplete,
      );
    } catch (error, stackTrace) {
      _logCheckFailure(call.toolName, error, stackTrace);
      return unknown;
    }
  }

  void _logCheckFailure(String toolName, Object error, StackTrace stackTrace) =>
      _logToolDiagnostic(
        toolName,
        ToolDiagnostic(
          exceptionType: error.runtimeType.toString(),
          message: 'The stored data could not be checked: $error',
          stackTrace: stackTrace,
        ),
      );

  Future<String> _requestPermission(
    AgentToolRun run, {
    required String toolCallId,
    required AgentTool tool,
    required Map<String, Object?> arguments,
    required String reason,
  }) async {
    final task = run.task;
    final attempt = run.attempt;
    final onPermissionDecision = run.onPermissionDecision;
    final onPermissionRequest = run.onPermissionRequest;
    await _tasks.markWaitingPermission(task.id);
    await _events.append(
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
        grant = await _cancellation.raceWithCancel(
          onPermissionDecision(request),
        );
      } else if (onPermissionRequest != null) {
        final granted = await _cancellation.raceWithCancel(
          onPermissionRequest(request),
        );
        grant = granted
            ? ToolPermissionGrant.allowOnce
            : ToolPermissionGrant.deny;
      } else {
        grant = ToolPermissionGrant.deny;
      }
    } on TaskCancelledSignal {
      await _events.append(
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
      await _events.append(
        taskId: task.id,
        attemptNumber: attempt,
        eventType: AgentEventType.permissionResolved,
        description: '${tool.name} permission could not be resolved',
        status: AgentEventStatus.failed,
        toolCallId: toolCallId,
        completedAt: DateTime.now(),
      );
      throw PermissionRequestFailure(error);
    }

    final granted = grant != ToolPermissionGrant.deny;
    final resolved = granted ? ApprovalState.approved : ApprovalState.denied;
    var resolvedDescription = '${tool.name} permission $resolved';
    if (grant == ToolPermissionGrant.allowForTask) {
      if (tool.risk == ToolRisk.external) {
        run.taskApprovedTools.addAll([
          for (final other in _allTools.all)
            if (other.risk == ToolRisk.external) other.name,
        ]);
        resolvedDescription = '${tool.name} permission approved (task scope)';
      } else {
        resolvedDescription =
            '${tool.name} permission approved (single call only; ${tool.risk} tools require per-call confirmation)';
      }
    }

    await _events.append(
      taskId: task.id,
      attemptNumber: attempt,
      eventType: AgentEventType.permissionResolved,
      description: resolvedDescription,
      status: granted ? AgentEventStatus.success : AgentEventStatus.failed,
      toolCallId: toolCallId,
      completedAt: DateTime.now(),
    );
    await _tasks.markRunning(task.id);
    _cancellation.throwIfCancelled();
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
}

/// Wraps an unexpected failure raised while obtaining tool permission so it is
/// not mistaken for a tool failure or a user cancellation.
class PermissionRequestFailure implements Exception {
  const PermissionRequestFailure(this.cause);

  static const userMessage = 'Permission request could not be completed';

  final Object cause;

  @override
  String toString() => 'Permission request failed: $cause';
}
