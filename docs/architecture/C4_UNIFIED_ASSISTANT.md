# LatentSpace Phase C4.1 — Unified Assistant Architecture

**Version:** 1.2
**Status:** App awareness, navigation, and inference budgeting implemented (M7-T7)
**Scope:** Phase C4.1 product and architecture direction, reconciled 2026-12-27 against `main` (`65e0ba6` + M7-T7)
**Related documents:** `APPLICATION_ARCHITECTURE.md`, `DATABASE_DESIGN.md`, `AI_RUNTIME_DESIGN.md`, `README.md`

---

## 1. Purpose

This document records the approved Phase C4.1 direction for turning LatentSpace into a
unified, general-purpose personal assistant. It exists to keep the product identity,
interface, agent responsibilities, permissions, database target, runtime coordination,
migration, and retention policy consistent across the project.

It distinguishes three things throughout:

- **Implemented:** behavior that exists in the code on `main`.
- **Approved direction:** decisions accepted for C4.1; most are now implemented, and remaining items are marked as such.
- **Proposed / future:** designs that are not part of the C4.1 first-release scope.

The actual implementation on `main` is the source of truth for current behavior. This
document distinguishes shipped behavior from remaining approved work and does not claim
that unbuilt features already exist.

---

## 2. Verified Current Baseline (2026-12-17)

The following was verified against the repository on `main` (`447d4fc`):

- The database schema version is **4** with **10 tables**, including `conversations` and
  `conversation_messages` alongside the eight earlier agent/config tables. See
  [`DATABASE_DESIGN.md`](DATABASE_DESIGN.md) §1.1–§1.2.
- The application exposes a **unified text Chat** through a global Assistant overlay,
  with conversations and messages persisted locally. Task History and Task Detail remain
  available as audit views; approval and permission UI live in the Assistant overlay.
- `AgentRunner.runTask` accepts **optional** `workspaceId`/`fileSystem`. The app-scoped
  registry is filtered for each task with `ToolRegistry.availableIn(environment)`: when no
  filesystem is supplied, `ToolCapability.fileSystem` is absent from the environment and
  the filesystem tools are excluded from that task's registry. The base registry is not
  changed.
- Chat and Agent Tasks generate through the shared application
  `InferenceCoordinator`.
- Risk-based tool permissions are implemented through the persisted Permission Prompt
  Mode (`ask_every_time`, `ask_destructive` default, `never_ask`). Understanding approval
  confirms the plan only and grants no tools. Ask-every-time prompts for every call,
  Ask-for-risky runs safe tools automatically and prompts for destructive, sensitive,
  and external tools, and Auto runs all four risk levels without prompts. Application
  safeguards (validation, availability, denial, cancellation, audit) apply in every mode.
- Conversations and messages have nullable `deleted_at` columns; conversations can be
  soft-deleted and restored. Agent tables still use hard-delete cascades, and retention
  durations are undecided.

These facts replace the earlier baseline recorded before C4.1 implementation.

---

## 2.1 M7-T7: Application Awareness & Resource Budgeting (2026-12-27)

The following was implemented to improve agent utility and reliability:

- **Application Knowledge:** The agent has a static catalog of application
  capabilities, data models, and navigation destinations (`ApplicationKnowledge`).
- **Context Awareness:** The agent is aware of the **current page** and **library
  state** (e.g., number of notes, scheduled events) to avoid redundant questions.
- **Inference Budgeting:** A deterministic prompt-trimming and tool-compaction
  subsystem (`InferenceInputBudget`) ensures agent prompts stay within the 4096-token
  input limit (using a ~3840-token safe budget) even with many tools or long context.
- **Narrow Navigation:** The agent can navigate between app destinations using
  `AppNavigationGateway` and the `open_app_destination` tool.
- **Microcopy & Progress:** Shared terminology and live/persisted progress updates
  ensure a consistent user experience during long-running tasks.

---

## 3. Unified Assistant Interface (Implemented for Text Chat)

Chat and Agent Tasks must not be presented as separate user-facing products.

The user interacts with **one unified Chat interface**. The same conversation shows:

- User and assistant messages.
- Task understanding and approval.
- Agent activity and progress.
- Permission requests.
- Task results.
- Errors and cancellation states.

**Agent Tasks remain an internal execution and audit mechanism.** The user should not
need a separate task-management surface to manage normal assistant work.

Task History and Task Detail remain available as audit views. Understanding review and
permission prompts are rendered inside the Assistant overlay, not on separate pages. The
unified text Chat is implemented through that overlay. Attachments and voice remain out
of scope for the first release.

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

**Current state:** the earlier conflict is resolved. `AgentRunner.runTask` accepts
optional `workspaceId`/`fileSystem`, and `AgentCoordinator` only loads a workspace when
the caller explicitly enables filesystem access. Without one, filesystem tools are
excluded from the registry. Workspace-backed filesystem execution remains available for
tasks that need it, and the existing workspace/filesystem code has not been deleted. Its
future role is still an open question.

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

The implemented pieces are `ConversationManager` (conversations and messages),
`AgentCoordinator` (orchestration over `AgentRunner`), `InferenceCoordinator` (shared
runtime access), and `ToolExecutor`/`ToolPermissionPolicy` (tool execution and
authorization). `AgentRunner` remains the execution loop behind the coordinator.

---

## 6. Tool Permission Model (Implemented)

The user approves the assistant's understanding of the requested task. That approval
confirms the understanding only; it grants no tool permissions, and the assistant selects
tools during execution from the available tool descriptions.

The implemented **Permission Prompt Mode** setting (shown in Settings as a permission
preset) controls when action approval prompts appear. It does not disable validation,
tool availability checks, authorization, cancellation, audit records, or system safety
rules.

### 6.1 Permission Prompt Modes

1. **Ask Every Time**
   - Ask the user before every tool action, including safe actions.
   - Each action requires its own approval; no task-level approval is cached.

2. **Ask Only for Destructive Actions** (default)
   - Safe tools run automatically.
   - Ask before destructive tools, such as deleting or overwriting user data.
     `Allow for task` is available for destructive tools.
   - `sensitive` and `external` tools require approval on every call.

3. **Never Ask / Auto**
   - Do not show action permission prompts.
   - All four risk levels (`safe`, `destructive`, `sensitive`, `external`) run
     automatically.
   - Do not block a tool only because of its risk level.
   - Validation, tool availability, explicit denial, configured hard blocks,
     cancellation, audit records, and error handling still apply.

### 6.2 Permission Decisions

When a permission prompt appears, keep the existing decisions:

- **Allow once.**
- **Allow for task.**
- **Deny.**

`Allow for task` is offered only for destructive tools in Ask-for-risky mode. It is
hidden in Ask-every-time, and `sensitive` or `external` tools never offer it.

A task-level permission must not become a permanent or workspace-wide permission.
Workspace-level permission memory remains a possible future capability. It is **not** part
of C4.1 implementation scope without further approval.

### 6.3 Non-Bypassable Security Rules

All three settings must respect these rules:

- The agent cannot change its own permission settings.
- The agent cannot grant itself permission.
- Understanding approval grants no tool permissions; the assistant selects tools and the
  application evaluates each call.
- Tool arguments must still be validated.
- Tool availability must still be checked.
- Operating-system permissions must still be respected.
- Actions blocked by system safety rules must never execute.
- Disabling permission prompts must not disable security checks.
- The model must not decide its own action risk classification. Use trusted tool metadata
  and policy.

### 6.4 Current Implementation

**Implemented (verified 2026-12-17):**

- Settings exposes a three-option **Permission preset**: "Ask every time", "Ask before
  sensitive operations" (default), and "Auto". They persist `ask_every_time`,
  `ask_destructive`, and `never_ask` through `SettingsRepository`.
- `AgentRunner` reads the persisted mode for each task and builds the tool permission
  policy from it.
- Understanding approval confirms the plan only; it carries no tool grant and no task
  scope.
- `ask_every_time` auto-approves nothing and caches no task-level approval.
- `ask_destructive` auto-approves safe tools, prompts for destructive, sensitive, and
  external tools, and caches `Allow for task` for destructive tools only.
- `never_ask` (Auto) auto-approves all four risk levels and shows no prompts. Explicit
  denials and configured hard blocks are still honored.
- Explicit denial always blocks the action.
- Argument validation, tool availability filtering, cancellation, audit records,
  structured error handling, and non-bypassable safety rules remain in force in every
  mode.

Permission requests appear inside the unified Chat (Assistant overlay). Task History and
Task Detail remain available as audit views.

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

**Current mapping (implemented):** progress events are persisted with structured types
and descriptions. `ChatActivityCard` renders the live Agent Task inside Chat and
translates raw tool identifiers into user-facing activity labels; the task detail view
keeps the full timeline, risk, and approval data for audit. The activity states are
represented by the agent task status and session phase (waiting, in progress, waiting for
permission, completed, failed, cancelled).

---

## 8. Conversation and Agent Data Model (Implemented Summary)

The C4.1 database direction is implemented in schemaVersion 4:

- `conversations` table.
- `conversation_messages` table.
- The approved message lifecycle is preserved: `generating`, `completed`, `cancelled`,
  `failed`.
- User messages are saved as `completed`.
- Assistant messages are created as `generating` before inference starts.
- Partial assistant content is preserved when generation fails or is cancelled.
- Only `completed` messages are included in the normal AI context.
- Database updates are buffered or throttled instead of writing every token.
- An optional nullable `conversation_id` link exists on Agent Tasks.

The relationship connects a task to the conversation that started it. Task audit
history remains separate from conversation messages. **Deleting a conversation must not
automatically delete its Agent Tasks or audit records.**

The implemented fields and indexes are recorded in
[`DATABASE_DESIGN.md`](DATABASE_DESIGN.md) §1.2, including the unique composite index on
`(conversation_id, sequence)`. Optional proposed extensions, such as message
`error_details` or `updated_at`, are explicitly labeled there and remain unimplemented
pending separate approval.

---

## 9. Shared Inference Coordinator (Implemented)

Chat and `AgentRunner` use **one application-level `InferenceCoordinator`**.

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
§13. **Current state (implemented):** `lib/core/ai/runtime/inference_coordinator.dart`
serializes access with a FIFO queue and one active generation, tracks owner operations
(chat and agent task), scopes cancellation to the owner, guards model
load/unload while generation is active or queued, and cancels active work on disposal.
Chat and `AgentRunner` use it through `inferenceCoordinatorProvider`.

---

## 10. Migration (Implemented)

The migration **database version 3 to version 4** is implemented.

Version 4 introduces:

- The two conversation tables.
- The nullable `conversation_id` column on Agent Tasks.

Existing Agent Tasks must be preserved. The migration must be additive and must not
rewrite or discard existing audit history.

**Current state:** schema version 4. The upgrade creates the two tables, adds
`agent_tasks.conversation_id`, and creates the conversation message indexes. It does not
rewrite or discard existing Agent Task audit history.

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

**Current implementation (verified 2026-12-15):**

- `conversations` and `conversation_messages` have `deleted_at` columns.
- `ConversationManager` implements soft delete and restore for conversations.
- Message soft delete exists only at the `ConversationDao` level; no UI or restore path
  is exposed.
- Agent Task deletion still cascades to events, tool calls, artifacts, and file snapshots
  through foreign-key `ON DELETE CASCADE` rules, which is hard-delete behavior.
- Retention durations and the eventual permanent-purge rule are undecided.

Reconciling the agent-table cascades with the retention policy remains a later approved
implementation phase. No source code is changed by this document.

---

## 12. C4 First-Release Scope (Approved)

**Status (2026-12-15):** the unified Chat interface, text conversations and messages,
local persistence, streaming responses, stop, generation error states, human-readable
activity, understanding approval, permission requests, the Permission Prompt Mode
setting, and explicitly starting Agent Tasks from Chat are implemented. **Continue
generation is not implemented** (only stop exists). The excluded items remain excluded.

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
| Risk-based tool permissions | Implemented | Three prompt modes; Auto approves all four risks; `sensitive`/`external` per-call outside Auto. |
| Configurable Permission Prompt Mode | Implemented | Settings "Permission preset"; default `ask_destructive`. |
| Approval and permission UI in Assistant overlay | Implemented | `UnderstandingReviewCard` and `PermissionPromptCard` (`permission_prompt_card.dart`). |
| Task history and detail views | Implemented | Audit view; opens from Home and Settings. |
| Unified Chat interface | Implemented | First text release through the Assistant overlay. |
| Conversation Manager | Implemented | `ConversationManager` over `ConversationDao`. |
| Agent Coordinator | Implemented | `AgentCoordinator` over `AgentRunner`. |
| Shared Inference Coordinator | Implemented | `InferenceCoordinator`; see `AI_RUNTIME_DESIGN.md` §13. |
| Conversation tables and `conversation_id` | Implemented | Migration 3 → 4 applied. |
| Human-readable activity in Chat | Implemented | `ChatActivityCard` translates tool identifiers. |
| Continue generation | Not implemented | Stop exists; continue behavior is undefined. |
| Systemwide soft delete and retention | Partial | `deleted_at` columns and conversation restore exist; retention undecided. |
| Attachments, voice input/output, voice commands, AI memory, cloud inference | Future / excluded | Not in first C4.1 Chat release. |

---

## 14. Open Questions and Decisions Needed

These items require project-owner confirmation where they remain open. They are recorded
here instead of being silently assumed:

1. **Optional conversation extensions.** `DATABASE_DESIGN.md` §1.2 labels
   `conversation_messages.error_details`, `conversation_messages.updated_at`, and
   additional indexes as optional proposed extensions. They require separate approval
   before implementation.
2. **Retention durations** for soft-deleted records are undecided.
3. **Workspace-level permission memory** requires a separate future review; do not add
   it to C4.1 scope.
4. **Future role of the workspace/filesystem code** in a general-purpose assistant must
   be reviewed separately.
5. **Legacy audit views:** Task History and Task Detail remain audit views. Decide
   whether they stay permanently, are redesigned, or are removed; there is no separate
   Agent Task approval screen to transition.
6. **Permanent purge behavior:** whether `conversation_messages` cascade on permanent
   conversation deletion after retention, or use a different archival rule.
7. **Long-conversation context policy** (window limits, summarization) is not specified.
8. **Partial-save throttling interval:** currently 500 ms in `StreamingMessageBuffer`;
   it may be tuned later.
9. **Permission Prompt Mode mapping and persistence:** implemented through the
   `permission_prompt_mode` setting and `AgentRunner`'s policy mapping. Per-task or
   workspace-wide overrides remain unapproved.
10. **Continue-generation behavior:** the first-release scope included continue behavior,
    but only stop is implemented. Decide whether "continue" resumes a cancelled or failed
    assistant message or starts a new generation from the current context.
11. **User-facing retry for interrupted tasks:** failed and interrupted tasks are
    classified as retryable and surfaced in History and Today's Focus, but there is no
    retry action. Decide whether to add one and what safety checks (fresh approval,
    attempt counting, permission scope) it requires.

---

## Unified Natural-Language Request Routing (Current Implementation)

Ordinary messages sent through the single Chat input (`ChatController.sendMessage`) are
classified by the local model. For conversational or non-executable messages, the same
model response includes both the intent classification and the user-facing answer, so
normal Chat does not run a second generation. The response is buffered until its
structured result is parsed, then persisted as the assistant message.

- **Conversational requests:** The classifier prompt asks for the complete reply in its
  `response` field. If a valid response is present, `ChatController` completes the
  assistant message directly. Malformed, inconclusive, or older responses without that
  field use the safe `ChatPromptBuilder` fallback path.
- **Ambiguous requests:** The same response may include a concise clarification question;
  no action is authorized while clarification is needed.
- **Actionable requests:** The classifier returns intent data only and routes authorized
  work through `AgentCoordinator` → `AgentRunner` → `ToolExecutor` →
  `ToolPermissionPolicy`. This Agent flow can require additional model generations.
- **Security & permissions:** Classification output never grants tool permission.
  Application validation and the existing understanding-approval and permission systems
  remain authoritative. Filesystem access stays disabled for automatic Agent routing.
- **Follow-up context:** Agent routing passes a bounded slice of recent completed
  conversation turns (`maxTurns = 6`, `maxCharsPerLine = 300`, whitespace-collapsed) into
  `AgentPromptBuilder` as reference context.
- **Explicit filesystem access:** The existing *Start Agent Task* button remains for
  users who explicitly want to toggle workspace filesystem access
  (`enableFilesystem: true`).
