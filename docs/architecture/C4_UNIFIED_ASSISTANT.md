# LatentSpace Phase C4.1 — Unified Assistant Architecture

**Version:** 1.0
**Status:** Approved product and architecture direction; implementation not started
**Scope:** Phase C4.1 documentation only (no application code)
**Related documents:** `APPLICATION_ARCHITECTURE.md`, `DATABASE_DESIGN.md`, `AI_RUNTIME_DESIGN.md`, `README.md`

---

## 1. Purpose

This document records the approved Phase C4.1 direction for turning LatentSpace into a
unified, general-purpose personal assistant. It exists to keep the product identity,
interface, agent responsibilities, permissions, database target, runtime coordination,
migration, and retention policy consistent across the project.

It distinguishes three things throughout:

- **Implemented:** behavior that exists in the code on `main`.
- **Approved direction:** decisions accepted for C4.1 but not yet implemented.
- **Proposed / future:** designs that are not part of the C4.1 first-release scope.

The actual implementation on `main` is the source of truth for current behavior. This
document does not claim that planned C4.1 features already exist.

---

## 2. Verified Current Baseline

The following was verified against the repository before this document was written:

- The current database schema version is **3** with **8 agent-centric tables**
  (`workspaces`, `agent_tasks`, `agent_events`, `agent_tool_calls`, `task_artifacts`,
  `file_snapshots`, `local_models`, `app_settings`). There are no conversation tables.
- The application currently exposes a **separate Agent Task screen** plus a task
  history view. There is no unified Chat interface. A responsive shell, Home dashboard,
  and Settings screen exist.
- `AgentRunner.runTask` currently **requires** a `workspaceId` and a
  `SandboxFileSystem`. The C3 flow provisions a single app-private development
  workspace using a temporary-directory backend.
- `AgentRunner` calls the `InferenceEngine` directly. There is no application-level
  shared inference coordinator.
- Task-scoped tool permissions are implemented: model-proposed `allowed_tools`, an
  explicit user-granted task scope, automatic execution for safe tools (and for scoped
  destructive tools in autonomous task mode), and mandatory per-call approval for
  `sensitive` and `external` tools.
- There is no soft-delete or retention mechanism. Deleting an Agent Task currently
  cascades to its events, tool calls, artifacts, and file snapshots at the database
  level.

These facts define the gap that C4.1 must close. They are documented as conflicts where
relevant below.

---

## 3. Unified Assistant Interface (Approved)

Chat and Agent Tasks must not be presented as separate user-facing products.

The user interacts with **one unified Chat interface**. The same conversation shows:

- User and assistant messages.
- Task understanding and approval.
- Agent activity and progress.
- Permission requests.
- Task results.
- Errors and cancellation states.

**Agent Tasks remain an internal execution and audit mechanism.** The user should not
need to open a separate Agent Task screen to manage normal assistant work.

The existing Agent Task and history screens may remain available during migration as
internal or audit views, but they must not remain the primary product surface once the
unified Chat ships.

---

## 4. General-Purpose Agent (Approved)

The agent is responsible for executing **general-purpose assistant tasks**, including:

- Researching information.
- Summarizing documents.
- Organizing information.
- Planning activities.
- Working with user-provided files.
- Using available integrations.

The application must **not** be designed around coding tasks. A coding workspace must
not be a requirement for Chat or Agent execution.

Existing workspace and filesystem code must **not be deleted** as part of C4.1. Its
future role must be reviewed separately.

**Current conflict:** `AgentRunner.runTask` requires a workspace and filesystem, and the
C3 interface provisions an app-private development workspace before running a task. This
is acceptable for the current filesystem-tool implementation but conflicts with the
approved target of not requiring a coding workspace for Chat or Agent execution.
Resolving it is planned work, not part of this documentation task.

---

## 5. Conversation and Agent Separation (Approved)

Keep these internal responsibilities separate:

| Responsibility | Owns |
| :--- | :--- |
| **Conversation Manager** | Conversations, messages, context, streaming, and cancellation. |
| **Agent Coordinator** | Task execution and orchestration. |
| **Shared Inference Coordinator** | Shared access to the local inference runtime. |
| **Tool Execution System** | Tool validation, authorization, execution, and results. |

These services work together behind the unified assistant interface. They must not be
collapsed into one component, and they must not duplicate the existing
`InferenceEngine`, `AgentRunner`, or `ToolExecutor` responsibilities.

The existing `AgentRunner` is the starting point for the Agent Coordinator role. The
existing `ToolExecutor` and `ToolPermissionPolicy` remain the tool execution and
authorization foundation.

---

## 6. Tool Permission Model (Approved)

The user approves the assistant's understanding of the requested task. The agent can then
use available tools without requiring the user to manually select every tool.

The approved direction adds a **Permission Prompt Mode** dropdown to the Settings screen.
The selected mode controls when action approval prompts appear. It does not disable
validation, authorization, task-scope enforcement, or system safety rules.

### 6.1 Permission Prompt Modes

1. **Ask Every Time**
   - Ask the user before every tool action, including safe actions.
   - Each action requires its own approval.

2. **Ask Only for Destructive Actions** (default)
   - Safe and normal actions run automatically within the approved task.
   - Ask before destructive actions, such as deleting or overwriting user data.

3. **Never Ask**
   - Do not show action permission prompts.
   - Actions may run automatically only when they pass all validation, authorization,
     task-scope, and safety checks.
   - If an action cannot proceed without a user decision, block it and explain why.
   - Never silently expand the approved task scope.

### 6.2 Permission Decisions

When a permission prompt appears, keep the existing decisions:

- **Allow once.**
- **Allow for this task.**
- **Deny.**

A task-level permission must not become a permanent or workspace-wide permission.
Workspace-level permission memory remains a possible future capability. It is **not** part
of C4.1 implementation scope without further approval.

### 6.3 Non-Bypassable Security Rules

All three settings must respect these rules:

- The agent cannot change its own permission settings.
- The agent cannot grant itself permission.
- Tool arguments must still be validated.
- Actions must remain within the approved task scope.
- Operating-system permissions must still be respected.
- Actions blocked by system safety rules must never execute.
- Disabling permission prompts must not disable security checks.
- The model must not decide its own action risk classification. Use trusted tool metadata
  and policy.

### 6.4 Current Implementation vs Approved Direction

**Current implementation (C2/C3):**

- Safe actions run automatically.
- Destructive tools can also run automatically when they are within the explicitly
  user-approved task scope and autonomous task execution is active.
- Actions outside the approved task scope must not run automatically.
- Existing `sensitive` and `external` tools still require per-call approval.
- Explicit denial always blocks the action.
- Existing permission checks remain accurately documented and must not be weakened.

**Approved C4.1 direction (not implemented):**

- Add the Permission Prompt Mode dropdown to Settings.
- The selected mode controls when action approval prompts appear.
- Risk classifications, task scope, validation, and non-bypassable safety rules remain in
  force in every mode.

The new Settings dropdown is not implemented. Permission requests currently appear in the
separate Agent Task screen and must be integrated into the unified Chat experience.

**Implementation note:** how the existing `sensitive` and `external` classifications map
to the three prompt modes must be defined during implementation using trusted tool
metadata and policy. The mapping must not weaken validation, task scope, or safety checks.

---

## 7. Human-Readable Activity Messages (Approved)

The UI must show understandable progress rather than raw tool names. Examples:

- Checking your information.
- Searching the internet.
- Reading the selected document.
- Preparing your schedule.
- Creating a document.
- Waiting for your permission.
- Checking the results.
- Task completed.
- Task failed.

Activity messages must be based on **structured execution events**. The model must not
be allowed to invent progress or report actions that have not happened.

Document these activity states:

- Waiting.
- In progress.
- Waiting for permission.
- Completed.
- Failed.
- Cancelled.

Internal tool identifiers should remain available for debugging and audit records, but
they should not be the default user-facing descriptions.

**Current mapping:** Progress events are persisted and rendered by the existing progress
timeline. The events currently include structured types and descriptions; the unified
Chat must present them as human-readable activity and must not surface raw tool names by
default.

---

## 8. Conversation and Agent Data Model (Approved Summary)

The approved C4.1 database direction is:

- Add a `conversations` table.
- Add a `conversation_messages` table.
- Preserve the approved message lifecycle: `generating`, `completed`, `cancelled`,
  `failed`.
- Save user messages as `completed`.
- Create assistant messages as `generating` before inference starts.
- Preserve partial assistant content when generation fails or is cancelled.
- Include only `completed` messages in the normal AI context.
- Use buffered or throttled database updates instead of writing every token.
- Add an optional nullable `conversation_id` link on Agent Tasks.

The relationship connects a task to the conversation that started it. Task audit
history remains separate from conversation messages. **Deleting a conversation must not
automatically delete its Agent Tasks or audit records.**

The approved fields and required indexes are recorded in
[`DATABASE_DESIGN.md`](DATABASE_DESIGN.md) §1.2, including the unique composite index on
`(conversation_id, sequence)`. Optional proposed extensions, such as message
`error_details` or `updated_at`, are explicitly labeled there and require separate
approval before implementation.

---

## 9. Shared Inference Coordinator (Approved Summary)

Chat and `AgentRunner` must use **one application-level Inference Coordinator**.

The coordinator must document and enforce:

- One active generation at a time initially.
- Shared generation coordination.
- Operation ownership.
- Scoped cancellation.
- Safe model loading and unloading.
- Prevention of runtime disposal during active generation.
- Proper runtime error handling.

The existing `InferenceEngine` remains the low-level runtime interface. The coordinator
sits above it and does not replace it.

Detailed behavior is recorded in [`AI_RUNTIME_DESIGN.md`](AI_RUNTIME_DESIGN.md)
§13. **Current state:** no coordinator exists; `AgentRunner` uses `InferenceEngine`
directly. This is planned C4.1 work.

---

## 10. Migration (Approved)

The approved migration direction is **database version 3 to version 4**.

Version 4 introduces:

- The two conversation tables.
- The nullable `conversation_id` column on Agent Tasks.

Existing Agent Tasks must be preserved. The migration must be additive and must not
rewrite or discard existing audit history.

**Current state:** schema version 3; migration not implemented.

---

## 11. Systemwide Soft Delete and Retention (Approved Policy)

The approved systemwide policy is:

- Soft delete is the default.
- Deleted records remain recoverable during the retention period.
- Hard delete happens only after the retention period expires.
- Related records must remain consistent during retention.
- Users can restore records before permanent deletion.
- Retention durations are not yet decided.

The policy applies to conversations, messages, Agent Tasks, audit records, notes,
schedules, finance records, AI memories, files, and other user-created information.

**Current implementation conflicts (not changed by this documentation task):**

- No implemented table has soft-delete columns.
- Agent Task deletion currently cascades to events, tool calls, artifacts, and file
  snapshots through foreign-key `ON DELETE CASCADE` rules, which is a hard-delete
  behavior.
- There is no restore path for deleted records.
- Conversation tables do not exist yet.

These conflicts must be addressed in a later approved implementation phase. No source
code is changed by this document.

---

## 12. C4 First-Release Scope (Approved)

### Included in the first Chat release

- Unified Chat interface.
- Text conversations and messages.
- Local message persistence.
- Streaming responses.
- Stop and continue behavior.
- Generation error states.
- Human-readable task activity.
- Understanding approval.
- Permission requests.
- Configurable Permission Prompt Mode setting (default: **Ask Only for Destructive Actions**).
- Explicitly starting Agent Tasks from Chat.

### Excluded from the first Chat release

- Attachments.
- Voice input and output.
- Voice commands.
- AI memory implementation.
- Cloud AI inference.
- Direct Chat tool execution outside the Agent Coordinator.

AI memory remains an important long-term LatentSpace capability, not an abandoned
feature.

---

## 13. Status Matrix

| Capability | Status | Notes |
| :--- | :--- | :--- |
| Agent execution loop and audit records | Implemented | `AgentRunner`, task/event/tool-call persistence. |
| Task-scoped tool permissions | Implemented | C2/C3 policy; `sensitive`/`external` per-call. |
| Configurable Permission Prompt Mode | Approved, not implemented | Settings dropdown; default **Ask Only for Destructive Actions**. |
| Separate Agent Task approval UI | Implemented | To be integrated into unified Chat. |
| Task history and detail views | Implemented | Remains an audit view. |
| Unified Chat interface | Approved, not implemented | Primary C4.1 UI goal. |
| Conversation Manager | Approved, not implemented | C4.1 service. |
| Agent Coordinator | Approved, not implemented | Builds on `AgentRunner`. |
| Shared Inference Coordinator | Approved, not implemented | See `AI_RUNTIME_DESIGN.md` §13. |
| Conversation tables and `conversation_id` | Approved, not implemented | Migration 3 → 4. |
| Human-readable activity in Chat | Approved, not implemented | Structured events already exist. |
| Systemwide soft delete and retention | Approved policy, not implemented | Retention durations undecided. |
| Attachments, voice input/output, voice commands, AI memory, cloud inference | Future / excluded | Not in first C4.1 Chat release. |

---

## 14. Open Questions and Decisions Needed

These items require project-owner confirmation before or during implementation. They are
recorded here instead of being silently assumed:

1. **Optional conversation extensions.** `DATABASE_DESIGN.md` §1.2 labels
   `conversation_messages.error_details`, `conversation_messages.updated_at`, and
   additional indexes as optional proposed extensions. They require separate approval
   before implementation.
2. **Retention durations** for soft-deleted records are undecided.
3. **Workspace-level permission memory** requires a separate future review; do not add
   it to C4.1 scope.
4. **Future role of the workspace/filesystem code** in a general-purpose assistant must
   be reviewed separately.
5. **Legacy Agent Task/History screens** must become internal audit views or be removed
   after the unified Chat ships; the transition policy is not decided.
6. **Permanent purge behavior:** whether `conversation_messages` cascade on permanent
   conversation deletion after retention, or use a different archival rule.
7. **Long-conversation context policy** (window limits, summarization) is not specified.
8. **Partial-save throttling interval** for streaming assistant messages is not
   specified.
9. **Permission Prompt Mode mapping and persistence.** Persisting the selected mode is an
   implementation detail. The mapping of existing `sensitive`/`external` classifications
   to the three modes must be defined during implementation without weakening the
   security rules. Per-task or workspace-wide overrides are not approved.
