# M7-T7 — Application Awareness, Centralized Inference Budgeting, Live and Persisted Progress, and Bounded Navigation

**Date:** 2026-12-27
**Status:** Audit/design/plan updated with approved review corrections. No application code has been modified and no checks have been run. Awaiting explicit implementation approval.
**Audit baseline (original):** detached `HEAD` at `68d7f3672ed38e623b02cb22e96885597abfc9f8` (`main`, merge PR #129 "model-driven-assistant").
**Post-M7-T6 baseline candidate (implementation base once approved):** `65e0ba6930e678b5e7d338e1e759e9da40f80d58` on branch `feature/remove-ai-runtime-test` (worktree `/root/development/projects/latentspace-app`). Do **not** implement against old `main` (`68d7f36`).

---

## A. Architecture Audit

### A.1 Git baseline and M7-T6 integration state (verified read-only)

| Worktree / branch | State | Notes |
| :--- | :--- | :--- |
| `/root/.local/share/opencode/worktree/9f2f6b/brave-canyon` | Detached `HEAD` at `68d7f3672ed38e623b02cb22e96885597abfc9f8` (`origin/main`) | Clean except this untracked audit/plan document. Old main baseline; contains AI Runtime Test, which must **not** be used as the implementation base. |
| `/root/development/projects/latentspace-app` | Branch `feature/remove-ai-runtime-test` at `65e0ba6930e678b5e7d338e1e759e9da40f80d58` | Merge-base with `main` is `68d7f36`; 8 commits remove AI Runtime Test. Contains uncommitted documentation edits to `docs/roadmap/PROJECT_MILESTONES.md` and `docs/superpowers/plans/2026-12-27-remove-ai-runtime-test.md` that must be preserved; **do not reset, discard, checkout, stash, or overwrite them**. |
| `main`, `origin/main` | `68d7f3672ed38e623b02cb22e96885597abfc9f8` | Old baseline; do not implement here. |
| Other remote branches | e.g. `origin/agents/finalize-latentspace-assistant` (`4dc2d18`), `origin/agents/latentspace-m7-t5-development` (`0974b49`), `feature/model-driven-assistant` (`3f9f19e`) | Not merged into current main or the M7-T6 branch; not part of this baseline and must not be mixed in without approval. |

Verified facts about the M7-T6 branch:
- Tracked files under `lib/features/testing/**` are removed; `test/features/testing/**` is removed; no production/test references to `AiRuntimeTestPage`, `AiRuntimeTestNotifier`, `AiRuntimeTestState`, or `runtimeTest` remain in tracked source/tests on `65e0ba6` (search over tracked files returned no matches in `lib`/`test`; remaining textual references are documentation/history/plan records and the roadmap M7-T6 history).
- `InferenceOperationKind` on the branch contains only `chat` and `agentTask`.
- Shared inference/model infrastructure is preserved (`InferenceCoordinator`, `InferenceEngine`, `LiteRtEngine`, `ModelDescriptor`, `ModelFileManager`, model repository).
- The uncommitted M7-T6 documentation edits record the removal verification and should remain in that worktree; they are not part of the approved code baseline unless the owner commits them separately.
- Current schema at the audited code is v9; M7-T6 branch changes to model table/repository files are documentation/comments only (no schema change observed).

**Git integration strategy (before any implementation):**
1. Inspect `git worktree list`, branches, and `git status` in both worktrees again; preserve the uncommitted M7-T6 documentation changes and state.
2. Confirm with the project owner that `65e0ba6930e678b5e7d338e1e759e9da40f80d58` (or a later clean commit chosen by the owner that includes any finalized M7-T6 docs) is the implementation base.
3. Create a clean dedicated implementation worktree/branch from that confirmed commit — proposed branch name `feature/m7-t7-application-awareness` — not from `68d7f36`, and not inside the M7-T6 worktree.
4. On that new worktree, verify AI Runtime Test is absent (`lib/features/testing` and `test/features/testing` absent, no `runtimeTest` operation/`AiRuntimeTest` references in source/tests) and record the exact base commit hash in the implementation report/PR.
5. Do not merge or create a PR without approval; do not modify the M7-T6 worktree's uncommitted files.

### A.2 Verified application architecture

LatentSpace is a Flutter/Dart, Riverpod, Drift SQLite, local-first app with feature pages → Riverpod controllers/providers → domain services → repositories/DAOs → Drift tables. Agent tools are constructed once at the composition root (`toolRegistryProvider`) and depend only on domain services.

**Shell/navigation**
- `AppShell` (`lib/features/shell/pages/app_shell.dart`) is `MaterialApp.home` (no named router table, no navigator key at baseline). `IndexedStack` shows four primary tabs: Home, Planner, Library, Finances; selected via `ShellNavigationController` / `shell_destination.dart`. Compact uses `FloatingNavigationBar`; wide uses `AppNavigationRail`.
- Global assistant overlay (`DraggableAssistantSheet`/`AssistantOverlay`) is a `Positioned.fill` child above the shell `Scaffold` in the same `Stack`. Opening starts a fresh conversation only when not already open; an in-flight run is never discarded.
- Pushed routes via `Navigator.of(context).push(MaterialPageRoute(...))`: Settings and About from shell/settings; Task History and Task Detail from Home/Settings; Note Editor from Library; Memory from Library; other feature sheets/dialogs. No deep-link/route-name registry; `FutureDestinationView` is unused.
- No Projects page/service/table/tool exists. AI Runtime Test exists only on old `68d7f36`, is removed on the M7-T6 branch, and is permanently excluded from the M7-T7 application inventory.

**Chat/agent orchestration**
- `ChatController` (`lib/features/chat/controllers/chat_controller.dart`, 980 lines) owns unified Chat send: ensure conversation, start assistant message, load up to 6 context turns (300 chars/line), bounded memory retrieval, available tools via `toolRegistryProvider.availableIn(const ToolEnvironment())`, `AssistantIntentRouter.classify`; actionable results hand off to `AgentCoordinator.runTask(...)`; non-actionable results use `ChatPromptBuilder` + `InferenceCoordinator.generate`.
- `AssistantIntentRouter` (502 lines) does model-driven JSON classification with local byte/char limits (`_maxLatestMessageBytes=8192`, `_maxOutputBytes=8192`, `_maxPromptBytes=16384`, context 6×300, ≤32 capabilities/90-char descriptions/4096-char block, ≤5 memories/1200 chars) and returns `safeFallback()` on limits/parse failure.
- `AgentCoordinator` wraps `AgentRunner.runTask`, loads a workspace only when `enableFilesystem`, runs completed-task workspace closeout and cancelled-task cleanup; it does not add a second agent loop.
- `AgentRunner` (`lib/core/ai/agent/agent_runner.dart`, 1238 lines) creates task/understanding flow, retrieves memories, runs understanding confirmation with corrections/parse retries, then an execution loop (max 10 steps) using `AgentPromptBuilder`. It enforces availability, argument validation, `ToolPermissionPolicy`, cancellation, and persists real events (`TASK_STARTED` only after understanding approval, tool/permission events, terminal events). Completion requires successful non-empty observations.
- `AgentPromptBuilder` (238 lines) injects fixed/trust-boundary/environment guidance, memory block, all tool descriptions/schemas, conversation context, user request/approved understanding/actions, and all previous observations; no token budgeting. `ChatPromptBuilder` (82 lines) similarly has no budget.
- `ToolExecutor` validates arguments, applies `ToolPermissionPolicy`, and invokes tools; risk levels `safe`, `destructive`, `sensitive`, `external`; modes `ask_every_time`, `ask_destructive` (default), `never_ask`; default auto-allows safe, prompts destructive (task approval available), always prompts sensitive/external per call; safeguards/validation/audit/cancellation always apply.

**Inference runtime**
- `InferenceCoordinator` (210 lines) serializes FIFO generation/load/unload and checks only non-empty prompt; operation kinds on post-M7-T6 base are `chat` and `agentTask`.
- `InferenceEngine` exposes only `loadModel(path)`, `generate(prompt)`, `cancel()`, `dispose()`; **no tokenizer/token count/context limit API**.
- `LiteRtEngine` forwards the raw prompt to native `InferenceChannelHandler.kt`, which calls `Conversation.sendMessageAsync(prompt)` without preflight length validation.
- `ModelDescriptor`/`local_models` contain no context-window/token-limit fields.
- `classifyInferenceFailure` maps known codes/messages to `contextLimit` but does not recognize the exact native `PlatformException(GENERATE_FAILED ... Input token ids are too long ... 4334>= 4096)` wording without new matching/wrapping.

**Persistence**
- Schema v9. Relevant tables: `agent_tasks`, `agent_tool_calls`, `agent_events`, `conversations`, `conversation_messages`, `app_settings`, `local_models`, `workspaces`, `notes`, `schedule_events`, `reminders`, `todo_items`, `finance_categories`, `finance_transactions`, `finance_budgets`, memory tables (`memory_items`, `memory_tags`, `memory_links`, `memory_events`), filesystem journal/snapshot tables, recovery tables.
- `agent_events` stores `taskId` (cascade), `attemptNumber`, monotonic `sequence`, `eventType`, `description`, `status`, optional `toolCallId`/`metadataJson`, timestamps. Token streams and hidden reasoning must never be persisted.

### A.3 Approved corrections applied to this plan

1. Centralized, configurable, model-independent token budget with 4096 observed input limit, 256 safety margin, 3840 initial estimated input budget; output reserve configurable and applied according to runtime limit semantics, not automatically subtracted for separate input/output limits.
2. Pre-approval progress is live-only (ephemeral UI/session state); no persisted Agent Task or fake event created for progress; persisted events continue after task exists.
3. Narrowly scoped navigation capability is in scope for Home, Planner, Library, Finances, Settings, Memory, Task History, and Task Detail (valid task ID only), via existing shell/navigation architecture with validation and safety preservation.
4. Bounded current-page awareness injected as contextual reference, never authorization.
5. Verified cross-feature relationships in `ApplicationKnowledge` only.
6. Capability taxonomy distinguishes available feature/read/write, UI-only, unavailable, and permission-required operations. Projects unavailable; AI Runtime Test permanently excluded.
7. Implementation baseline is post-M7-T6 (`65e0ba6` pending owner confirmation), preserving the separate worktree's uncommitted docs and never basing on old main.
8. Verification restricted to focused tests, `flutter analyze`, formatting checks, `git diff --check`, and targeted regression tests; no full Flutter suite, Android builds, or device benchmarks without separate approval.
9. Documentation/roadmap/changelog updates follow existing conventions; no unnecessary application version bump.

---

## B. Application Capability Inventory

Source verified at `68d7f36`; the M7-T6 branch removes only the AI Runtime Test feature. Inventory below excludes AI Runtime Test permanently.

| Feature | UI entry | Controller / state | Domain service | Repository / DAO / tables | Existing agent tools | Missing capabilities | Reads / writes | Permission requirements |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Shell / Navigation** | Primary destinations via bottom bar/rail; global assistant overlay; Settings account action | `AppShell`, `ShellNavigationController`, `AssistantOverlayController`, `ChatController` | None (UI/navigation) | None | None at baseline; **M7-T7 adds narrow navigation tool** | No current-page awareness at baseline; no bounded navigation tool; no route/destination registry for model | Navigation/UI state only; assistant toggle starts new conversation only when closed | Navigation must go through `ToolExecutor` policy; validate destination/parameters; no arbitrary route; preserve pending approvals and active task state |
| **Home** | Primary tab "Home"; links to Task History, Task Detail (Today's Focus) | `HomePage`, today-focus widget/provider, history providers | Aggregates feature providers; no dedicated Home service | Reads scheduling/task/notes/finance data via feature DAOs/providers (`todo_items`, `schedule_events`, `reminders`, etc.) | None | No Home/Today's Focus agent read tool; UI-only aggregate; no Home-specific action | Read-only display | N/A (UI-only) |
| **Planner (Events, Reminders, To-dos)** | Primary tab "Planner"; agenda list by day/kind; create/edit/complete/delete sheets; local notifications | `PlannerPage`, planner providers, `PlannerEntry` | `SchedulingService` (`UpcomingAgenda`, `SchedulingTime`, recurrence) | `schedule_events`, `reminders`, `todo_items`; scheduling DAOs; `reminderNotificationServiceProvider` | 14 tools: `create_event`, `read_event`, `update_event`, `delete_event`, `list_upcoming`, `create_reminder`, `read_reminder`, `update_reminder`, `delete_reminder`, `create_todo`, `read_todo`, `update_todo`, `delete_todo`, `complete_todo` | No item-level UI navigation tool; labels generic at baseline; no direct occurrence expansion tool beyond `list_upcoming` | Reads: read/list/upcoming; Writes: create/update/delete/complete (soft deletes; linked reminders disabled on event/todo delete; completing todo disables linked reminders) | Reads `safe`; writes `destructive`; reversibility reads noSideEffects, deletes/complete reversible per contract, updates irreversible; default mode auto-allows safe, prompts destructive (task-level approval allowed), always prompts sensitive/external |
| **Library (Notes)** | Primary tab "Library"; search, note tiles, pushed `NoteEditorPage`; Memory action | `LibraryPage`, library providers, `NoteEditorPage` | `NotesService` | `notes`, `notes_dao` | 6 tools: `list_notes`, `search_notes`, `read_note`, `create_note`, `update_note`, `delete_note` | No note open/navigation tool; no notes↔memory automatic relationship; no tag/link model; labels present for these tools | Reads: list/search/read bounded summaries/excerpts with truncation flag; Writes: create/update/delete (soft delete) | Reads `safe`; writes `destructive`; reversibility reads noSideEffects, writes reversible |
| **Finances** | Primary tab "Finances"; month header/switcher; summary; budgets; transactions; category/budget/transaction sheets | `FinancesPage`, finance providers, month data model | `FinanceService` (+ `FinanceSummary`, `Money`) | `finance_categories`, `finance_transactions`, `finance_budgets`; finance DAOs | 13 tools: `list_finance_categories`, `create_category`, `update_category`, `delete_category`, `list_transactions`, `create_transaction`, `update_transaction`, `delete_transaction`, `summarize_spending`, `list_budgets`, `create_budget`, `update_budget`, `delete_budget` | No finance item navigation/selection tool; no export/import; no recurring-finance tool; labels generic at baseline | Reads lists/summaries (flags uncategorized/mixed currencies); Writes create/update/delete (soft delete; transaction optional active category; one active budget per category; deleting category soft-deletes active budget and leaves transactions treated as uncategorized) | Reads `safe`; writes `destructive` and tool contracts mark `irreversible`; default policy prompts destructive |
| **Memory** | Pushed `MemoryPage` from Library; search/filter/kind; edit sheet; soft delete | `MemoryPage`, memory providers, `memory_edit_sheet` | `MemoryService`; `MemoryRetriever` for relevance retrieval | `memory_items`, `memory_tags`, `memory_links`, `memory_events`; memory DAOs | 5 tools: `list_memories`, `read_memory`, `save_memory`, `correct_memory`, `delete_memory` | No memory UI nav baseline; no sensitive/restricted exposure by design; no hard purge; no agent tool for links/filtering beyond normal active items; labels generic | Reads: active normal-sensitivity list/read; Writes: save/correct/delete (normal sensitivity; corrections create revisions; delete soft; sensitive/restricted never returned) | Reads `safe`; writes `destructive`, tool contracts `irreversible`; sensitive/restricted excluded |
| **Settings** | Pushed `SettingsPage` from account action; searchable rows (Permission Prompt Mode, Theme, Text Size, Task History, About) | `SettingsPage`, permission/theme/text-scale controllers | `SettingsRepository` over `app_settings` | `app_settings` via `settings_dao` | None | No read/change tools; UI-only; model cannot read current permission mode/theme/text scale; navigation to Settings added by M7-T7 | Reads/writes local preferences (`permission_prompt_mode`, theme, text scale, legacy key) | UI-only today; any future permission-change tool would be high-sensitivity explicit action and cannot be granted by model |
| **Task History** | Pushed `TaskHistoryPage` from Home/Settings | `TaskHistoryPage`, history providers | Read side of `AgentTaskRepository`/`AgentEventRepository` | `agent_tasks`, `agent_events` | None | No history search/read tool; no agent retry/cancel tool; UI-only; navigation added by M7-T7 | Read-only task list | UI-only; future actions must preserve runner approval/audit invariants |
| **Task Detail** | Pushed `TaskDetailPage(taskId)` from Home/History; metadata, timeline, tool risk/approval, recovery card | `TaskDetailPage`, history providers, `TaskProgressTimeline`, `RecoveryCard` | Read side of task/event repositories and recovery services | `agent_tasks`, `agent_tool_calls`, `agent_events`, recovery/journal/snapshot tables | None | No agent tool; timeline coarse; needs live/persisted progress updates; navigation added with valid task ID validation | Read-only audit view; recovery actions use existing explicit UI/service confirmation | UI-only read; recovery has explicit user confirmation; no assistant bypass |
| **Research** | No dedicated page/route found; assistant-tool only | None (agent tool driven) | `ResearchService` (SSRF-safe fetcher, DuckDuckGo HTML search, source reader) | No dedicated persisted research tables found; source records in tool output | 2 tools: `web_search`, `read_webpage` | No Research UI destination, saved-research browsing, or source persistence; labels generic at baseline | Reads public web only; bounded results/excerpts with source records; untrusted-content handling | Both `external`; default policy requires explicit per-call approval; never task-cached; safety/SSRF validation remains in auto mode |
| **Filesystem / Workspace** | No dedicated page; optional workspace enablement via task start dialog/options; tools only when `ToolCapability.fileSystem` supplied | `AgentCoordinator` workspace loader, task start dialog, runner environment | Workspace/sandbox services (`SandboxFileSystem`, snapshots, journal, reversal/cleanup) | `workspaces`, `file_snapshots`, `domain_action_journal`, `reversal_failure_reports`, `task_artifacts` | 5 tools: `read_file`, `search_files`, `create_file`, `edit_file`, `organize_files` | No workspace browsing/navigation destination; no note↔file relationship; labels present at baseline | Reads inside sandbox workspace; writes create/edit/organize with snapshots/journal before mutation; cleanup/recovery via existing services | Reads `safe`; writes `destructive`; reads noSideEffects, create/edit/organize reversible per contract; filesystem capability absent unless explicitly enabled |
| **Projects** | Not present | — | — | — | — | **Unavailable feature**; must never be claimed as available or planned-as-shipped | — | — |

### B.1 Capability accuracy taxonomy (required for `ApplicationKnowledge`)

Every catalog entry must carry explicit, verified classification:
- **`availableFeature`** — a shipped UI destination/area exists (does not imply assistant can read/write its data).
- **`availableReadOperation`** — an actual registered agent tool exposes a read operation; bound to verified tool name(s).
- **`availableWriteOperation`** — an actual registered agent tool exposes a write operation; bound to verified tool name(s); must also carry its real risk/permission requirement.
- **`uiOnlyFeature`** — user can use it in UI, but no agent tool exposes it (e.g., Home/Today's Focus, Settings, Task History/Detail, planner month/agenda interactions beyond listed tools).
- **`unavailableFeature`** — no shipped capability (Projects; also explicitly unexposed operations such as sensitive-memory access through agent tools, finance import/export, note↔memory link tooling unless later implemented).
- **`permissionRequiredOperation`** — derived from the actual tool risk/policy metadata (e.g., writes are destructive and prompt in default mode; research is external and requires explicit per-call approval; ask-every-time prompts all tools); catalog must not weaken or misstate this.

Accuracy rules:
1. Page existence ≠ assistant data modification. A feature with a page but no write tool must be marked UI-only/unavailable for writes.
2. Domain service existence ≠ agent tool coverage. Catalog operations must reference actual registered tools or be marked UI-only/unavailable.
3. Permission-required flags must match registry/tool risk and policy tests; re-derive or validate rather than hardcode conflicting copies.
4. Projects remains unavailable. AI Runtime Test is not listed at all (not even as unavailable).
5. Catalog tests must cross-check every referenced tool name against the actual composed registry and shell destinations against `ShellDestination`/known pushed routes.

### B.2 Verified cross-feature relationships (for `ApplicationKnowledge`)

Only relationships observed in schema/models/services may be described; no inferred joins or unsupported operations.

| Relationship | Verified evidence | Bounded description / limitation |
| :--- | :--- | :--- |
| **Events ↔ reminders ↔ to-dos** | `reminders.eventId` optional FK → `schedule_events.id` (`onDelete: setNull`); `reminders.todoId` optional FK → `todo_items.id` (`onDelete: setNull`). `SchedulingService` enforces a reminder links to an event or a todo, not both, and requires active parents. `SchedulingService` soft-deletes event/todo and disables linked active reminders; completing a todo disables linked reminders. | "A reminder can reference one active event or one active to-do; deleting the event/todo or completing a to-do disables linked active reminders. A reminder cannot link to both." Do not claim reminders can link to multiple items. |
| **Finance transactions ↔ categories; budgets ↔ categories** | `finance_transactions.categoryId` nullable FK → `finance_categories.id`; `FinanceService` requires an optional category id to name an active category. `finance_budgets.categoryId` → active category, one active budget per category; deleting a category soft-deletes its active budget and leaves transactions stored/tracked as uncategorized. | "Transactions may reference an active category; budgets belong to an active category and only one active budget exists per category. Deleting a category leaves its transactions stored as uncategorized." |
| **Notes ↔ saved memories** | `notes` table has no memory fields/FK. `MemoryItems.sourceType` allows `'notes'` with optional soft `sourceId`; `MemoryLinks` supports generic `targetType`/`targetId` with `derived_from`, `mentions`, `supersedes` relationships (no FK/integrity/existence validation in `MemoryPolicy`). `MemoryService.contribute/correct` accepts links; existing memory agent tools do not expose link management; Library links to `MemoryPage` as a sibling screen. | "Memory entries can record notes as a source or generic link target, but no automatic note→memory linkage or referential integrity exists; Library opens Memory as a separate screen. Do not claim a note automatically updates/creates memories or that link operations are exposed to the agent unless tools exist." |
| **Agent tasks ↔ execution history/tool calls** | `AgentTasks.conversationId` nullable FK → `conversations.id` (`setNull` on conversation delete); `userMessageId`/`assistantMessageId` are plain ids; `workspaceId` nullable FK → `workspaces.id` (`setNull`) with `workspaceLabel` snapshot; `AgentEvents.taskId` and `AgentToolCalls.taskId` cascade from `agent_tasks`; Task Detail read-only shows events/tool calls. | "Tasks belong to a conversation and optionally a workspace snapshot; their events and tool calls form execution history. Conversation/workspace removal preserves task audit by nulling links (workspace label snapshot remains)." |
| **Memory ↔ generic targets** | `MemoryLinks.targetType`/`targetId` generic, no FK/existence validation; `MemoryPolicy.validateLinks` only validates shape/safety/limits. | Describe as generic stored reference only; never claim verified live link to a domain row without a domain lookup. |

### B.3 Application-awareness gaps addressed by plan

- No structured catalog distinguishing feature/read/write/UI-only/unavailable/permission-required capabilities.
- No bounded current-view awareness; model cannot adapt follow-ups to Finances/Planner/Library.
- No verified relationship knowledge.
- No narrow navigation tool; no route validation/tests.
- No live pre-approval progress; no full tool microcopy coverage.
- Tool descriptions are bounded only in intent classifier, and no knowledge layer limits what is injected.

---

## C. Inference and Token Audit

### C.1 Observed failure and call sites

Reported failure: `PlatformException(GENERATE_FAILED, Status Code: 3. Message Input token ids are too long. Exceeding the maximum number of tokens allowed: 4334>= 4096)`.

Call sites verified:
- `ChatController` → `AssistantIntentRouter.classify` (`chat`): local byte limits only.
- `ChatController` non-actionable branch → `ChatPromptBuilder` → `InferenceCoordinator.generate` (`chat`): no size budget.
- `AgentRunner` understanding loop → `AgentPromptBuilder.buildUnderstandingPrompt` (`agentTask`): no size budget; grows with context/memories/tool list/corrections/parse feedback.
- `AgentRunner` execution/reasoning/verification loop → `AgentPromptBuilder.buildExecutionPrompt` (`agentTask`): no size budget; includes full JSON tool specs and all accumulated observations (up to 10 steps).
- `MemoryRetriever` bounds item count/chars locally, not total prompt tokens.
- `InferenceCoordinator.generate` checks only non-empty prompt; raw string reaches native `Conversation.sendMessageAsync(prompt)`.
- `AiRuntimeTestController` existed only at old `68d7f36`; removed on M7-T6 and out of scope.

Root causes: no centralized token budget; no tokenizer/model limit metadata; unbounded prompts across chat/understanding/execution; byte/char heuristics are not tokens; accumulated observations/corrections; raw native overflow not classified.

### C.2 Approved centralized token-budget policy

- **Model-independent manager:** `InferenceInputBudget` and `InferenceTokenEstimator` contain no model-specific branching; policy values are injected/resolved outside the budget manager.
- **Initial policy values:**
  - Observed model input limit: **4,096 tokens**.
  - Safety margin: **256 tokens**.
  - Initial estimated input budget: **3,840 tokens**.
  - Output reserve: **configurable**; default behavior does **not** subtract it from the input limit when the runtime treats input and output limits separately. Apply output reserve only when policy explicitly configures a shared-total limit behavior. For the observed runtime error (`Input token ids ... 4334>= 4096`), the observed limit is an input limit, so default `limitMode = separateInputAndOutput` and `outputReserveTokens` does not reduce the 3,840 estimate.
- **Policy shape:** `inputLimitTokens` (default 4096), `safetyMarginTokens` (default 256), `limitMode` (`separateInputAndOutput` default; optional `sharedTotalLimit`), `outputReserveTokens` (configurable, default 0/not applied in separate mode). Effective estimated input budget = `inputLimitTokens - safetyMarginTokens` (3,840 default), minus `outputReserveTokens` only in `sharedTotalLimit` mode (bounded to ≥0). No automatic subtraction assumption. Policy is configurable (e.g., via existing `app_settings` or future model metadata) without tying manager code to a model.
- **Estimator honesty/limitations:** no tokenizer exists in `InferenceEngine`; do not claim exact token counting. Use a deterministic conservative estimator (Unicode/UTF-8-aware, section/message overhead, JSON/schema overhead, safety bias) that approximates an upper bound; document in code and docs that actual token counts vary by model/tokenizer, language, JSON/code content, and special tokens. Tests must use focused fixtures and assert conservative behavior/bounds, not claim exact tokenization. Calibration or benchmark claims require approval and must not be fabricated.
- **Section-aware planning:** callers construct typed `PromptSection`s; protected sections (fixed safety/trust/permission guidance, latest user request, required response format, approved understanding/goal where relevant) are never dropped. Trimming order: compact verbose tool descriptions/tool specs while keeping real tool names/required schema; trim/drop optional application knowledge and memories; drop older conversation first; compact/drop older observations (preserve current failure/success truth); shorten parse-error feedback; if protected minimum still exceeds budget, return typed budget-exceeded failure (safe context-limit message) and do not call engine. Current page context and app knowledge are bounded, non-protected context.
- **Coordinator hard guard:** `InferenceCoordinator.generate` rejects estimated-oversize prompts before dispatch using injected policy/estimator, throwing typed `contextLimit` failure; `classifyInferenceFailure` also recognizes exact native overflow wording variants (`Input token ids are too long`, `Exceeding the maximum number of tokens allowed`, `GENERATE_FAILED` token overflow) as `contextLimit`. Diagnostics contain section kinds/counts only, no raw prompts/secrets.

---

## D. Progress Audit

### D.1 Existing persisted progress

- `agent_events` table + `AgentEventRepository.append`/`appendIfAbsent` (transactional sequence per task/attempt). Persisted types: `TASK_STARTED` (after understanding approval), `TOOL_STARTED`, `TOOL_FINISHED`, `PERMISSION_REQUESTED`, `PERMISSION_RESOLVED`, `TASK_COMPLETED`, `TASK_FAILED`, `TASK_CANCELLED`, `TASK_INTERRUPTED`, `TASK_RETRY_INITIATED`.
- UI: `ChatActivityCard` maps existing types to labels; `TaskProgressTimeline` renders persisted event descriptions; `TaskDetailPage` shows timeline/tool risk/approval/recovery. `toolActivityLabel` explicitly maps 5 filesystem + 6 notes tools; scheduling/finance/memory/research fall back to humanized tool names. Empty states: "Preparing the task…", "Waiting for progress…".

### D.2 Approved progress design

**Pre-approval progress (live-only):**
- Display live progress during actual preparation work using ephemeral live state in the assistant/session UI (e.g., a transient progress label/state in `ChatState`/activity card), **never** persisted to `agent_events`, and **never** by creating an Agent Task merely to show progress.
- Real steps only, with short telegraphic microcopy, e.g.:
  - When intent/request understanding actually runs: `Understanding your request...`
  - When available feature/knowledge lookup actually runs: `Checking available features...`
  - When saved-memory retrieval actually runs: `Looking through your saved information...`
  - When planning/understanding proposal generation actually runs: `Planning the steps...`
- Emit/clear only around actual async operations; replace with next real state or clear on failure/cancel/completion. No timers, percentages, or synthetic events; if a step is skipped/no-op, do not show it.
- Pre-approval progress must not claim an operation/feature is available before validation; it describes work actually being performed.

**Post-task persisted progress:**
- Once an Agent Task exists, continue using the existing persisted `AgentEvents` system and views. Add new event type constants only for real post-task phases if implemented (e.g., tool selected, verification started/completed, navigation requested/completed if navigation occurs during a task) with backward-compatible handling; no pre-approval persisted stages, no synthetic events.
- Keep existing event semantics/ordering/terminal accuracy and cancellation cleanup unchanged.

**Presentation/diagnostics:**
- Shared presentation mapping (e.g., `lib/shared/agent_status_display.dart` or dedicated progress copy helper) supplies short human-readable microcopy for every stage and every registered tool (including all scheduling/finance/memory/research tools), preserving existing filesystem/notes labels for existing tests.
- Diagnostics (raw errors, stack traces, prompts, internal identifiers) stay in logs/structured metadata, never user-facing progress text; sanitize hostile tool names.
- Tests cover live pre-approval label lifecycle (appears only during real work, clears on result/failure/cancel, no DB writes/task creation), persisted event rendering, all tool microcopy, diagnostics separation.

---

## E. Technical Design

### E.1 Application knowledge (`lib/core/ai/application_knowledge/`)

- `application_knowledge_models.dart`: immutable descriptors for app areas, destinations, operations/capabilities (`capabilityKind` taxonomy from B.1, optional `toolName`, `requiresPermission` derived/validated), verified data relationships (B.2), UI-only/unavailable status. No source code fields/excerpts, no raw table dumps, no hidden instructions.
- `application_knowledge_catalog.dart`: curated entries for shipped areas only (Home, Planner, Library, Finances, Memory, Settings, Task History, Task Detail, Navigation, Research, Filesystem/workspace). Projects marked unavailable; AI Runtime Test omitted entirely. Capability tool references cross-checked against actual registry; navigation destination references against validated destination enum/existing routes.
- `application_knowledge_retriever.dart`: deterministic relevance selection from task text, bounded conversation context, current visible destination, and available tools/environment; top-N bounded entries only; never injects full inventory. Knowledge is reference data, not authorization; model still must use actual available tools through `ToolExecutor`/policy.
- Integration: `AssistantIntentRouter`, `ChatPromptBuilder`, and `AgentPromptBuilder` include a bounded, clearly delimited knowledge block only when relevant; statements must not claim unavailable operations (e.g., "Projects" never appears as available; UI-only areas explicitly say no assistant action tools; page existence does not imply write access). Tests enforce no source code/secret patterns and no known absent feature names as available.

### E.2 Current page awareness

- Add a bounded, read-only `CurrentViewContext` (destination id, human label, optional valid taskId for Task Detail, area/capability hints from catalog; never user content, task payloads, or raw route names/arguments) derived from existing `ShellNavigationController` for primary tabs and existing route pushes/route observer for known pushed pages. Unknown/unrecognized views are reported as unknown, never guessed.
- Feed this as a low-priority contextual prompt section (bounded; can be trimmed by token budget) to intent/chat/agent builders. Mark clearly: "Current page context is contextual reference only; it grants no tool permission or capability." Available tools remain exactly those from `registry.availableIn(environment)`; permission/approval policy unchanged.
- Tests: viewing Finances biases relevant finance knowledge/follow-up interpretation; Planner/Library similarly; current page never expands tool availability or bypasses approval; bounded size; unknown page yields no fabricated context.

### E.3 Narrow application navigation

- Add a supported destination enum/service backed by existing `ShellNavigationController` for primary tabs (Home, Planner, Library, Finances) and existing pushed page entry points for Settings, Memory, Task History, Task Detail. Add only the minimal navigation hook needed for delegated route opening (e.g., a root `GlobalKey<NavigatorState>` attached to existing `MaterialApp` with a thin navigation coordinator calling `Navigator.push(MaterialPageRoute(builder: existing page))`); no arbitrary route names, no dynamic route strings, no deep links, no new navigation framework. If any destination cannot be safely opened through the existing architecture while preserving overlay/task/approval state, implement only what is safe and document that limitation instead of inventing a workaround.
- Tool contract: one narrow tool (working name `open_app_destination`) taking validated destination (enum) and optional `taskId` only for Task Detail. Reject unknown destinations, invalid/missing taskId, and taskId not corresponding to an existing task (read-only validation via task repository/service). Never pass caller-supplied widget builders/routes/arguments.
- Safety:
  - All navigation goes through `ToolExecutor` and permission policy like any tool (risk classification reviewed during implementation; default navigation has no domain data mutation/reversibility impact but must not bypass policy; ask-every-time prompts every tool; no special-case bypass).
  - Do not cancel/modify active `AgentRunner` task, chat state, pending understanding review, or permission prompts. Primary tab switches happen beneath the overlay so pending prompts remain visible. For pushed routes that could cover a pending approval/understanding card or active task requiring a prompt, either keep assistant on top using existing overlay architecture or refuse safely, preserving task/dialogs; document the chosen limitation. Navigation tests must verify pending permission and understanding review survive unchanged.
  - Navigation is separate from domain data modification: no writes, no service calls for notes/scheduling/finance/memory; only destination change and existing-task ID read validation.
- Tests: each supported destination from assistant overlay and normal app state; invalid destination/taskId rejected; task detail valid/invalid ID; navigation preserves full-screen overlay/pending permission dialog/understanding review/active task state; no arbitrary route execution; navigation tool's availability/permission follows registry policy; no domain writes.

### E.4 Centralized budget and progress modules

- Budget: `lib/core/ai/runtime/budget/inference_token_estimator.dart`, `inference_budget_policy.dart`, `inference_input_budget.dart`; used by `AssistantIntentRouter`, `ChatPromptBuilder`, `AgentPromptBuilder`, hard guard in `InferenceCoordinator`; `classifyInferenceFailure` overflow matching. No model-specific logic in budget manager; policy configurable; estimator limitations documented.
- Progress: ephemeral live pre-approval state in `ChatState`/session state and UI; post-task uses existing `AgentEventRepository`/`AgentEvents`; shared microcopy mapping; no persisted pre-approval events; no task creation for progress; no fake animation/timer events.
- Preserved architecture: single `AgentRunner`, `AgentCoordinator`, `InferenceCoordinator`, `ToolExecutor`/policy, domain-service boundaries; no second loop/executor, no direct DB access from tools/UI, no permission/approval/cancellation bypass, no keyword routing, no AI Runtime Test.

---

## F. Implementation Plan

**Approved task sequence (corrected):**
- **Task 0 — Baseline & integration gate** (must complete first)
- **Task 1 — Application knowledge catalog, capability taxonomy, relationships, relevance retrieval**
- **Task 2 — Centralized inference budget (estimator, policy, section planner)**
- **Task 3 — Current-page awareness and bounded navigation capability**
- **Task 4 — Chat/intent integration: knowledge, current page, budget, live pre-approval progress**
- **Task 5 — Agent integration: knowledge, current page, budget in understanding/execution**
- **Task 6 — InferenceCoordinator hard guard & failure classification**
- **Task 7 — Post-task persisted progress & shared microcopy (diagnostics separated)**
- **Task 8 — Documentation, roadmap, changelog, and final focused verification**

Detailed task contracts follow.

### Task 0 — Baseline and integration gate

- **Objective:** Establish the clean post-M7-T6 implementation base without disturbing existing work.
- **Expected files:** none in M7-T6 worktree; new implementation worktree/branch only after approval. Read-only git inspection.
- **Dependencies:** Explicit human implementation approval.
- **Steps:** inspect all worktrees/branches and status; preserve M7-T6 worktree's uncommitted docs; confirm base commit `65e0ba6930e678b5e7d338e1e759e9da40f80d58` or owner-committed successor; create clean branch/worktree (proposed `feature/m7-t7-application-awareness`) from that commit; verify AI Runtime Test absent (`lib/features/testing`, `test/features/testing`, `runtimeTest`/`AiRuntimeTest` in source/tests); record exact base commit; do not merge/PR without approval.
- **Focused tests:** baseline source search check; `git status`/`diff --check`; optional focused existing smoke tests only if needed.
- **Acceptance criteria:** Dedicated clean worktree/branch exists from the exact confirmed post-M7-T6 commit; AI Runtime Test absent; M7-T6 worktree uncommitted changes untouched; exact base commit reported.

### Task 1 — Application knowledge catalog, taxonomy, verified relationships, retrieval

- **Objective:** Provide structured verified knowledge of available features/capabilities/relationships with relevance-scoped retrieval.
- **Expected files:** new `lib/core/ai/application_knowledge/application_knowledge_models.dart`, `application_knowledge_catalog.dart`, `application_knowledge_retriever.dart`; tests under `test/core/ai/application_knowledge/`.
- **Dependencies:** Task 0.
- **Steps:** define models with capability kinds (`availableFeature`, `availableReadOperation`, `availableWriteOperation`, `uiOnlyFeature`, `unavailableFeature`, `permissionRequiredOperation`), optional verified tool bindings, permission metadata; encode catalog entries for shipped features (Home, Planner, Library, Finances, Memory, Settings, Task History/Detail, Navigation, Research, Filesystem/workspace); mark Projects unavailable; exclude AI Runtime Test entirely; encode only B.2 verified relationships; implement deterministic bounded retrieval; write integrity tests.
- **Focused tests:** retriever relevance/bounds/empty/unrelated/multi-intent; catalog↔registry tool sync; destinations↔shell/routes sync; capability accuracy (page ≠ write; no sensitive-memory tools; Projects unavailable; no AI Runtime Test names); relationship assertions match schema/services; no source code/secret patterns in entries.
- **Acceptance criteria:** Only relevant bounded knowledge returned; every tool binding exists in registry; taxonomy and permissions accurate; no invented operations/relationships; no Projects/AI Runtime Test availability claims; tests pass.

### Task 2 — Centralized inference budget

- **Objective:** Implement model-independent configurable `InferenceInputBudget`/policy/estimator with priority section planning and typed budget failure.
- **Expected files:** new `lib/core/ai/runtime/budget/inference_token_estimator.dart`, `inference_budget_policy.dart`, `inference_input_budget.dart`; tests under `test/core/ai/runtime/budget/`.
- **Dependencies:** Task 0 (can run independently of Task 1).
- **Steps:** implement conservative deterministic estimator with documented limitations (no exact token claim); policy defaults input limit 4096, margin 256, estimated budget 3840, `limitMode` default separate input/output so output reserve not auto-subtracted; configurable output reserve applied only in shared-total mode; model-independent manager; typed sections/protected priority/trim order; typed budget-exceeded result; diagnostics with kinds/counts only.
- **Focused tests:** estimated budget math defaults (4096 − 256 = 3840), separate-mode ignores output reserve, shared-total subtracts it, configurable overrides; property tests total ≤ budget when feasible; protected sections retained; trim order; oversized protected minimum returns failure; Unicode/JSON conservative estimates; no model-specific branches.
- **Acceptance criteria:** Default policy yields 3,840 estimated input budget; output reserve behavior matches configured runtime semantics; protected sections can never be dropped; safe typed failure when impossible; tests pass.

### Task 3 — Current-page awareness and narrow navigation

- **Objective:** Provide bounded current-destination context and a narrowly scoped, validated application navigation tool integrated with existing shell/navigation.
- **Expected files:** new current-view tracker/context and navigation service/tool under appropriate core/ai/agent/tools + shell/chat provider wiring; minimal hook in `lib/app.dart`/`app_shell.dart` only if required and approved by architecture; tests under `test/features/shell/` and tool tests.
- **Dependencies:** Task 0; Task 1 (destination catalog) and Task 2 (for prompt integration tests if combined; can implement tracking/navigation core independently).
- **Steps:** derive bounded `CurrentViewContext` from `ShellNavigationController` + known pushed route visibility; no persistence/content; add narrow `open_app_destination` tool with fixed destination enum + optional `taskId` for Task Detail validated via existing task repository/read service; delegate primary tabs to existing `ShellNavigationController`, pushed pages to existing page entry points; no arbitrary route strings; ensure pending permission/understanding dialogs and active task state preserved (tab switches under overlay safe; for pushed routes that risk covering/hiding pending approval or active prompt, refuse safely or preserve via existing overlay; document limitation if any destination cannot safely open); tool executes through standard registry/`ToolExecutor` policy.
- **Focused tests:** tracker for primary tabs and pushed known pages/unknown; bounded context; navigation destinations from overlay and normal state; valid/invalid task IDs; reject arbitrary destinations; pending permission/understanding/active task preservation; no domain writes; permission/availability policy applied; overlay remains functional.
- **Acceptance criteria:** All approved destinations that can safely open do so via existing architecture; unsafe cases documented and safely refused; no arbitrary route execution; validation/permission/state preservation tests pass.

### Task 4 — Chat, intent, live pre-approval progress integration

- **Objective:** Wire knowledge, current page, and budget into intent/non-actionable chat paths and show honest live-only pre-approval progress.
- **Expected files:** `lib/features/chat/services/assistant_intent_router.dart`, `chat_prompt_builder.dart`, `chat_controller.dart`, chat state/activity widget(s), related tests.
- **Dependencies:** Tasks 1, 2, 3.
- **Steps:** build typed sections using budget; inject bounded relevant knowledge + current page context (reference-only); keep capability list/available tools truthful and parser/fallback semantics; add ephemeral live pre-approval progress updates only while actual intent/knowledge/memory/planning work runs; clear/replace on completion/failure/cancel; never persist or create tasks for progress; add tests.
- **Focused tests:** existing intent router/parser/fallback tests; budget bounds with large context/memories; relevant vs irrelevant knowledge/current-page context; current page does not expand tools/permissions; live progress appears only during real async steps and clears; no DB/task writes for live progress; hostile content sanitized.
- **Acceptance criteria:** Chat/intent prompts never exceed policy budget; knowledge/current page bounded and non-authoritative; live pre-approval progress honest and ephemeral; existing behavior preserved; tests pass.

### Task 5 — Agent understanding/execution budget, knowledge, current page integration

- **Objective:** Apply budget, relevant knowledge, current-page context, and observation compaction to agent understanding/execution prompts.
- **Expected files:** `lib/core/ai/agent/agent_prompt_builder.dart`, `lib/core/ai/agent/agent_runner.dart`, related tests.
- **Dependencies:** Tasks 1, 2, 3 (and Task 4 for shared live progress state if agent preflight uses it).
- **Steps:** refactor builders to typed sections + budget; inject bounded relevant knowledge/current page; compact older `AgentStepObservation`s while preserving tool name/error/truthfulness of current step; budget corrections/parse feedback; keep completion/verification and max-step rules unchanged; ensure pre-approval progress in agent path stays live-only/no persisted pre-approval events.
- **Focused tests:** long multi-step observations bounded; latest/error observation preserved; protected request/approved understanding/safety retained; tool specs valid; oversized protected minimum returns safe failure without engine call; existing runner tests; pre-approval progress no DB writes.
- **Acceptance criteria:** Agent understanding/execution prompts never exceed budget; trimming preserves real outcomes; no fake progress/persisted pre-approval events; behavior unchanged for small prompts; focused tests pass.

### Task 6 — InferenceCoordinator hard guard and failure classification

- **Objective:** Add preflight rejection in shared coordinator and classify native overflow as context limit.
- **Expected files:** `lib/core/ai/runtime/inference_coordinator.dart`, `lib/core/ai/runtime/inference_failure.dart`, tests.
- **Dependencies:** Task 2.
- **Steps:** guard `generate` with same estimator/policy before dispatch; throw typed `contextLimit`; extend classification for exact overflow messages/PlatformException; preserve user-safe message; no prompt content in diagnostics.
- **Focused tests:** oversized prompt never reaches fake engine; observed wording variants classify `contextLimit`; existing coordinator serialization/cancel/load/unload tests; safe message unchanged.
- **Acceptance criteria:** No estimated-oversize prompt reaches engine; observed native overflow classified safely; tests pass.

### Task 7 — Post-task persisted progress, microcopy, diagnostics separation

- **Objective:** Extend real persisted progress after task existence and provide consistent short user-facing labels across all tools/stages.
- **Expected files:** `lib/core/ai/agent/agent_status.dart` (new constants if needed), `agent_runner.dart` (real stage emission), shared progress/display helper, `chat_activity_card.dart`, `task_progress_timeline.dart`, `task_detail_page.dart`, tests including `activity_labels_test.dart`.
- **Dependencies:** Tasks 3–6 (navigation/tool events, budget/live progress integration).
- **Steps:** add only real post-task event types/phases if needed; emit only for actual work; keep pre-approval live-only; explicit purpose-level microcopy for every registered tool (preserve existing filesystem/notes labels) and new event types; shared mapping for live and persisted views; sanitize/no diagnostics in user strings; keep raw details in logs/metadata.
- **Focused tests:** label coverage all registry tools + new event types; widget tests live card/timeline/detail; existing activity label expectations preserved; hostile names sanitized; diagnostics not surfaced; no persisted pre-approval events; cancellation/failure statuses accurate.
- **Acceptance criteria:** All tools/stages have short human microcopy; persisted events are real post-task only; diagnostics separated; existing tests pass.

### Task 8 — Documentation, roadmap, changelog, final focused verification

- **Objective:** Record delivered behavior in project docs/history per conventions without version bump, and verify with allowed checks.
- **Expected files:** architecture docs (`docs/architecture/C4_UNIFIED_ASSISTANT.md`, `APPLICATION_ARCHITECTURE.md`, `AI_RUNTIME_DESIGN.md`, `DATABASE_DESIGN.md` if relevant), `docs/roadmap/PROJECT_MILESTONES.md` (only approved existing format/progress record; do not invent/reorder roadmap tasks), `CHANGELOG.md` append-only entry per existing format/development version; no `pubspec.yaml`/version file changes unless separately approved.
- **Dependencies:** Tasks 0–7.
- **Steps:** run focused test files for all touched modules; run `flutter analyze`; run formatting check on changed Dart files (`dart format --output=none --set-exit-if-changed <changed-files>`); run `git diff --check`; review diff for scope/security/no AI Runtime Test/no secret leakage; update docs/roadmap/changelog per conventions; report exact commands/results and any limitations.
- **Focused tests:** all new tests plus targeted regression tests for intent router, activity labels, agent runner completion/observations, tool registry permission audit, inference coordinator/failure, chat controller, navigation/shell, knowledge/catalog.
- **Acceptance criteria:** All allowed verification passes or limitations explicitly reported; no full-suite/Android build/device claims; docs/roadmap/changelog updated appropriately; no unnecessary app version bump; no out-of-scope features (Projects, AI Runtime Test) introduced.

---

## Verification strategy (strict scope)

Allowed during implementation:
- Focused tests (`flutter test <specific files> --reporter=compact`), including new task tests and targeted regressions for touched modules.
- `flutter analyze`.
- Formatting checks on changed Dart files.
- `git diff --check` and `git status`/diff review.

Explicitly **not** run under this plan without separate approval:
- Full `flutter test` suite.
- Android builds (`flutter build apk ...`).
- Device/emulator benchmarks or on-device inference checks.
- Any claims of exact token counts or full-suite success.

---

## Approval gate

Implementation must not begin until explicit approval is given. Before coding, confirm:
1. Implementation base commit `65e0ba6930e678b5e7d338e1e759e9da40f80d58` (or owner-designated clean successor including finalized M7-T6 docs).
2. New implementation branch/worktree name (proposed `feature/m7-t7-application-awareness`).
3. Any push/commit/PR expectations once implementation is complete (no merge/PR without approval).
