/// Lifecycle states for an agent task.
///
/// Kept as string constants so database rows remain readable and easy to
/// migrate. Repositories validate against these sets before writing.
abstract final class AgentTaskStatus {
  static const queued = 'queued';
  static const running = 'running';
  static const waitingPermission = 'waiting_permission';
  static const completed = 'completed';
  static const failed = 'failed';
  static const interrupted = 'interrupted';
  static const cancelled = 'cancelled';

  static const all = <String>{
    queued,
    running,
    waitingPermission,
    completed,
    failed,
    interrupted,
    cancelled,
  };

  /// States that represent a task still occupying the single active slot.
  static const active = <String>{queued, running, waitingPermission};

  /// The states a task may enter [next] from. Every ending is final.
  static Set<String> before(String next) => switch (next) {
    running => const {queued, waitingPermission},
    waitingPermission => const {running},
    completed => const {running},
    failed || cancelled || interrupted => active,
    _ => const {},
  };

  /// States from which a task may be retried.
  static const retryable = <String>{failed, interrupted};
}

/// What the stored evidence says about the goal of a task, next to its status.
///
/// None of them says that the user got what they wanted. `AGENT_ENGINE.md`, "Goal
/// outcome", has the rules.
enum GoalOutcome {
  /// Everything the assistant tried is done, and the stored data confirms it.
  allConfirmed('all_confirmed'),

  /// Something was looked up, and nothing else was tried.
  lookedUp('looked_up'),

  /// Something is done, and something else is not.
  partial('partial'),

  /// Something may have been changed, but nothing confirms it.
  unverified('unverified'),

  /// Something was tried, and nothing came of it.
  notAchieved('not_achieved'),

  /// The assistant was going to change something, but never tried.
  noChange('no_change');

  const GoalOutcome(this.wire);

  /// The stored value.
  final String wire;

  static GoalOutcome? fromWire(String? wire) =>
      values.where((value) => value.wire == wire).firstOrNull;
}

/// Human review state for a completed task result.
abstract final class AgentValidationStatus {
  static const notRequired = 'not_required';
  static const pending = 'pending';
  static const approved = 'approved';
  static const rejected = 'rejected';

  static const all = <String>{notRequired, pending, approved, rejected};
}

/// Observable event types written to the activity timeline.
abstract final class AgentEventType {
  static const taskStarted = 'TASK_STARTED';

  /// An area was opened for an action. Says what was meant, not what happened.
  static const intentRecorded = 'INTENT_RECORDED';
  static const toolStarted = 'TOOL_STARTED';
  static const toolFinished = 'TOOL_FINISHED';
  static const permissionRequested = 'PERMISSION_REQUESTED';
  static const permissionResolved = 'PERMISSION_RESOLVED';
  static const taskCompleted = 'TASK_COMPLETED';
  static const taskFailed = 'TASK_FAILED';
  static const taskCancelled = 'TASK_CANCELLED';
  static const taskInterrupted = 'TASK_INTERRUPTED';
  static const taskRetryInitiated = 'TASK_RETRY_INITIATED';
}

/// Status of an individual activity event.
abstract final class AgentEventStatus {
  static const running = 'running';
  static const success = 'success';
  static const failed = 'failed';
  static const cancelled = 'cancelled';

  static const all = <String>{running, success, failed, cancelled};
}

/// Stable keys and values for structured event metadata.
///
/// Cancellation metadata records only what the runner actually observed; it
/// never claims an exact cancellation time.
abstract final class AgentEventMetadata {
  static const cancellation = 'cancellation';
  static const toolOutcome = 'tool_outcome';

  /// What the assistant told the user before the task started.
  static const introduction = 'introduction';

  /// The assistant's own name for a step. It says what was meant, not what
  /// happened.
  static const activity = 'activity';

  /// The area and the action of an intent.
  static const area = 'area';
  static const action = 'action';

  /// Cancellation was already requested when the tool Future settled.
  static const observedAtToolSettlement = 'observed_at_tool_settlement';

  /// Cancellation was first observed at the checkpoint after the tool settled
  /// and its result or audit had been persisted. It may have happened during
  /// persistence or just after it completed.
  static const observedAtResultPersistenceCheckpoint =
      'observed_at_result_persistence_checkpoint';

  static const completed = 'completed';
  static const failed = 'failed';
  static const cancelled = 'cancelled';
}

/// Lifecycle states of a domain action journal entry.
abstract final class JournalEntryStatus {
  static const pending = 'pending';
  static const reversing = 'reversing';
  static const failed = 'failed';
  static const skipped = 'skipped';

  static const all = <String>{pending, reversing, failed, skipped};

  /// States that block deletion of the owning task.
  ///
  /// Failed entries are preserved for recovery, so they keep blocking until
  /// recovery resolves and deletes them.
  static const blocking = <String>{pending, reversing, failed};
}

/// Risk classification used by the permission policy.
abstract final class ToolRisk {
  static const safe = 'safe';

  /// Adds or edits something inside LatentSpace.
  static const change = 'change';

  /// Deletes something, or changes files outside LatentSpace.
  static const destructive = 'destructive';
  static const sensitive = 'sensitive';
  static const external = 'external';

  static const all = <String>{safe, change, destructive, sensitive, external};
}

/// Permission decision recorded for a tool call.
abstract final class ApprovalState {
  static const notRequired = 'not_required';
  static const pending = 'pending';
  static const approved = 'approved';
  static const denied = 'denied';

  static const all = <String>{notRequired, pending, approved, denied};
}

/// Persistent user preference controlling tool permission prompts during task
/// execution.
///
/// The C4.1 Permission Prompt Mode replaces the legacy two-mode setting.
/// Any other stored value, including the removed `ask_every_time`, reads as
/// [defaultMode].
abstract final class PermissionPromptMode {
  static const settingKey = 'permission_prompt_mode';
  static const askDestructive = 'ask_destructive';
  static const neverAsk = 'never_ask';
  static const defaultMode = askDestructive;

  static const all = <String>{askDestructive, neverAsk};
}

/// Legacy C2/C3 permission preference retained for migration compatibility.
abstract final class TaskPermissionMode {
  static const settingKey = 'task_permission_mode';
  static const autonomous = 'autonomous';
  static const requirePermission = 'require_permission';
  static const defaultMode = requirePermission;

  static const all = <String>{autonomous, requirePermission};
}
