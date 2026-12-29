# LatentSpace — Project Milestones and Development Roadmap

**Document:** `docs/roadmap/PROJECT_MILESTONES.md`
**Purpose:** Main development roadmap and progress tracker
**Status:** Active
**Last updated:** 2026-12-29
**Last verified against:** `origin/main` at `eb65228` on 2026-12-29

---

## 1. Project Vision

LatentSpace is a local-first personal AI assistant.

It should help users manage their daily lives through one assistant that can understand requests, plan tasks, use approved tools, work with personal information, and verify its actions.

LatentSpace should not become a collection of unrelated features or separate chatbots.

All capabilities should work through a shared agent system, permission system, and personal data foundation.

### Core capabilities

1. General AI assistance and task execution.
2. Notes and personal knowledge.
3. Scheduling, events, reminders, and to-dos.
4. Internet research.
5. Personal finance.
6. Shared memory and knowledge across capabilities.

---

## 2. Development Principles

Every milestone must follow these principles.

### Architecture

- Extend the existing working architecture. Do not rebuild working systems without a proven reason.
- Keep domain logic separate from UI code.
- Use OOP and constructor-based dependency injection.
- Keep capabilities modular.
- Use shared systems where appropriate instead of creating duplicate systems.

### Data and security

- Local-first storage for personal data.
- The application controls permissions. The AI cannot grant itself permission.
- Sensitive and external actions must follow the permission system.
- Use database transactions where data consistency matters.
- Verify results before reporting that an action succeeded.

### Development quality

- Write tests alongside implementation.
- Update architecture and feature documentation.
- Avoid unrelated changes.
- Keep each milestone reviewable and independently testable.
- Do not mark work complete based only on code being written.
- **Maintain inference budget:** Keep input prompts within the 4096-token limit.
- **Application awareness:** Ensure the assistant remains aware of the app's state and capabilities.

---

## 3. Milestone Status

Statuses must reflect verified repository work, not assumptions.

- **Not Started:** Work has not begun.
- **In Progress:** Work is being investigated or implemented.
- **Blocked:** Work cannot continue until a dependency is resolved.
- **Review:** Implementation is ready for review but not yet accepted.
- **Complete:** Acceptance requirements have been verified and the work has been merged.
- **Deferred:** Intentionally postponed with a recorded reason.

| ID | Milestone | Current status |
|---|---|---|
| M0 | Application Identity and Documentation | Complete |
| M1 | General Agent Foundation | Complete |
| M2 | Notes and Personal Knowledge | Complete |
| M3 | Scheduling and Reminders | Complete |
| M4 | Internet Research | Complete |
| M5 | Personal Finance | Complete |
| M6 | Shared Memory | Complete |
| M7 | Integration, Reliability and Release Readiness | Complete |
| M7-T7 | Application Awareness & Inference Budgeting | Complete |
| M8 | Reliable Assistant | In Progress |
| M9 | Alpha Readiness | Not Started |
| M10 | Beta Readiness | Not Started |
| M11 | Version 1.0 | Not Started |
| M12 | Attachments and Voice | Deferred |
| M13 | Search by Meaning | Deferred |
| M14 | Cloud Sync, Accounts and Encrypted Backup | Deferred |
| M15 | More Platforms | Deferred |

M0 to M7 built the foundation. M8 to M11 lead to version 1.0. M12 to M15 are deferred because
the project owner decided on 2026-12-29 that version 1.0 is Android only and works offline. See
[`PRODUCT_VISION.md`](../PRODUCT_VISION.md).

### Verified status notes (2026-12-27)

These notes record what the repository actually shows. They are not assumptions carried over from earlier reports.

- **M7-T7 is Complete.** Application awareness (catalog, page context, library summary), centralized inference budgeting (trimming, tool compaction, observation compaction), narrow navigation (`open_app_destination` tool), and shared microcopy for live/persisted progress are implemented and verified. All 2,215+ tests pass, including new suites for budgeting and compaction. Architecture docs and CHANGELOG are updated.

- **M0 is Complete.** The application identity rename to `com.latentspace.app` is merged (`0157ff3`, PR #14, merge commit `141a232`), and the architecture documentation reconciliation is merged (PR #16, merge commit `8b0d648`).
- **M1 is Complete.** M1-T1 (general tool availability) is merged in PR #18 (merge commit `a3cd25a`), M1-T2 (general prompts and activity labels) is merged in PR #20 (merge commit `128cac5`), M1-T3 (structured tool execution outcomes) is merged in PR #22 (merge commit `d226aef`), M1-T4 (domain service injection seam) is merged in PR #24 (merge commit `bc4e248`), M1-T5 (permission and audit regression matrix) is merged in PR #26 (merge commit `5b9951e`), M1-T6a (understanding approval separated from tool permissions) is merged in PR #28 (merge commit `fba3227`), and M1-T6 (architecture documentation) is merged in PR #30 (merge commit `76c8d3b`). The general tool environment, generalized prompts/activity labels, a structured tool execution result contract, an explicit agent-tool composition point, permission/audit regression coverage for domain tools, and reconciled architecture documentation now exist, and production domain tools were added later under M2. See M1 for the preserved systems and the task sequence.
- **M2 is Complete.** M2-T1 (Notes database schema) is merged in PR #32 (merge commit `02ec1e4`), M2-T2 (Notes DAO) is merged in PR #33 (merge commit `bcb9b63`), M2-T3 (Notes domain service) is merged in PR #35 (merge commit `1bb3697`), M2-T4a (Notes providers and safe read tools) is merged in PR #37 (implementation commit `da90284`, merge commit `5350982`), M2-T4b (destructive Notes tools) is merged in PR #39 (implementation commit `26426b9`, merge commit `3ad5330`), and M2-T5 (Library UI for Notes) is merged in PR #72 (implementation commit `b02c99f`, merge commit `8a21edd`). The notes table, DAO, domain service, Notes providers, safe read tools (`list_notes`, `search_notes`, `read_note`), destructive write tools (`create_note`, `update_note`, `delete_note`), and the Library UI (list, search, create, edit, confirmed soft delete, loading and safe error states) exist. The Notes read tools are registered in the normal Chat tool registry, so the assistant can use saved notes when answering. M2 is Complete.
- **M4 is Complete; M5 is Complete; M6 is Not Started; M7 is In Progress.** M3-T1 (scheduling data foundation) is merged in PR #74 (merge commit `9d6b4f5`): the `schedule_events`, `todo_items`, and `reminders` tables, a v6 → v7 migration that preserves existing data, three typed DAOs, and the UTC epoch millisecond converter exist. M3-T2a (time engine and recurrence expansion, the first part of M3-T2) is merged in PR #76 (merge commit `9300566`): `SchedulingTime` handles zone-bound wall-clock conversion and `RecurrenceRule`/`expandOccurrences` handle bounded, DST-correct recurrence, with the `timezone` dependency added. M3-T2b (scheduling domain service) is merged in PR #78 (merge commit `842465b`): `SchedulingService` owns validation, UTC storage, soft delete/restore and the parent-reminder lifecycle over the three DAOs, and `UpcomingAgenda` builds the bounded upcoming agenda. M3-T3 (scheduling agent tools) is merged in PR #82 (merge commit `b4af82f`): 14 agent tools read and change events, reminders and todos only through `SchedulingService`, with bounded read output and permission-gated writes. M3-T4 (local notifications) is merged in PR #80 (merge commit `636a8bd`) and M3-T5 (planner UI) in PR #81 (merge commit `b48af02`), with review fixes in PR #85 (merge commit `fa13e5f`) and PR #84 (merge commit `cc091b5`), Planner notification integration in PR #86 (merge commit `b59c8ab`), and the verification-findings fix in PR #87 (merge commit `47c9355`). The Planner is now a working scheduling view with create, edit, complete and confirmed delete for events, reminders and to-dos, and local reminder notifications are implemented for Android and iOS. Independent M3 verification at `b59c8ab` returned QA PASS, TechLead APPROVE and SecurityReliability FINDINGS (five low-severity reliability issues, all fixed in M3-T6); `main` at the M3 closeout passes `flutter analyze` (only the known pre-existing info) and the full suite (1498 tests). No shared-memory domain service, table, or tool exists. The Finances screen is now a working UI over the finance domain service, and the finance agent tools are registered in the Chat tool registry; Library is the working Notes library, the Planner is implemented, and the research tools are registered too. The broader 11-table domain schema in the architecture documents remains a proposed design; the Notes, scheduling and finance tables are implemented. M7 integration and reliability work has begun: M7-T1 T1–T15 are merged, including general successful-task cleanup and explicit recovery of preserved journal entries. A remaining limitation is documented: `pending` entries left by a crashed (interrupted) task are shown by the recovery assessment but are not recovered by the explicit recovery path, which covers preserved `failed`/`reversing` entries; pending entries belong to the cancelled-task cleanup path. M4 is Complete: M4-T1 (research network foundation) is merged in PR #89 (merge commit `f718c2c`), M4-T2 (search and extraction) in PR #90 (`383bd52`), M4-T3 (research agent tools) in PR #91 (`196c13f`), M4-T4a (end-to-end research tests and documentation) in PR #92 (`0a7242e`), and M4-T5 (verification fixes) in PR #93 (`99aafa0`). The assistant can now search the web and read pages through an SSRF-safe fetcher with per-call approval, untrusted-content wrapping, bounded output and retained sources, and the research layer is documented in `docs/architecture/RESEARCH_DESIGN.md`. Independent M4 verification returned QA PASS WITH PARTIALS, TechLead CHANGES REQUESTED and SecurityReliability FINDINGS (no high severity); the findings were fixed in M4-T5 and `main` at `99aafa0` passes `flutter analyze` (only the known pre-existing info) and the full suite (1652 tests). M5 has started: M5-T1 (finance data foundation) is merged in PR #95 (merge commit `718a568`), adding the `finance_categories`, `finance_transactions` and `finance_budgets` tables with a v7 → v8 migration that preserves existing data, bounded-query indexes and three typed DAOs; `main` at `718a568` passes `flutter analyze` (only the known pre-existing info) and the full suite (1703 tests). M5-T2 (finance domain service) is merged in PR #97 (merge commit `6668a1d`): the `Money` value object (integer minor units plus ISO 4217 currency, exact arithmetic, formatting and validated parsing), `FinanceService` over the three DAOs with typed errors and soft delete/restore, `FinanceSummary` calculations (monthly income/expense/net, per-category totals, budget progress) with explicit incomplete-data flags, and Riverpod wiring; `main` at `6668a1d` passes `flutter analyze` (only the known pre-existing info) and the full suite (1807 tests). M5-T3 (finance agent tools) is merged in PR #99 (merge commit `826b7f2`): 13 finance tools (four safe reads and nine permissioned destructive writes) call `FinanceService` only, with bounded output, truncation flags and fixed, data-free error mapping. M5-T4 (Finances UI) is merged in PR #100 (merge commit `8797d19`): a month switcher, per-currency summary, budget progress, day-grouped transactions, transaction/budget/category sheets, and loading, empty and safe error states. `main` at `8797d19` passes `flutter analyze` (only the known pre-existing info) and the full suite (1881 tests). Independent M5 verification at `ed99ee1` returned TechLead APPROVE (minors only) and SecurityReliability FINDINGS (no High: one Medium silent integer overflow in money math and five Low issues); the findings are fixed in PR #102 (merge commit `db17957`) and `main` after the M5 closeout passes `flutter analyze` (only the known pre-existing info) and the full suite (1893 tests). M6 Shared Memory has started: M6-T1 (W1) memory data foundation is merged in PR #104 (merge commit `4754494`) - the four memory tables on schema v9 with a v8 -> v9 migration that preserves existing data, seven indexes, typed DAOs and providers (69 new tests; 1962 tests pass); the M6 plan and design are recorded on the M6-T0 task.

Status was checked with Git history and ancestry, `README.md`, `CHANGELOG.md`, and the source tree. Unmerged branches do not count as completed work.

---

## 4. Development Milestones

## M0 — Application Identity and Documentation

**Goal:** Establish the correct application identity and make project documentation match the actual implementation.

### Scope

1. Finish the application package and bundle identifier rename.
2. Review the complete diff.
3. Add the required changelog entry.
4. Run available tests and platform checks.
5. Commit and merge through a pull request.
6. Review all architecture documents against the merged code.
7. Correct outdated architecture descriptions, database details, and implementation references.

### Current progress (verified 2026-12-15)

- **Merged:** application identity rename in `0157ff3` (PR #14). Android namespace/applicationId, Kotlin package paths, iOS/macOS bundle identifiers, Linux application ID, and Windows metadata were updated.
- **Recorded in `CHANGELOG.md` (`1.3.0-dev.12`):** `flutter analyze` had no new issues; 353 tests passed; the debug APK built and its application ID was verified with `apkanalyzer`. iOS, macOS, Windows, and Linux builds were not run on the Linux host.
- **Data migration risk documented:** Android treats the new application ID as a separate app; data under `/data/user/0/com.example.latentspace/` is not inherited and no automatic migration is implemented (`CHANGELOG.md`, `README.md`).
- **Complete (2026-12-15):** architecture documentation reconciliation (scope items 6–7) and the final review that every architecture document matches the merged implementation were merged as PR #16 (merge commit `8b0d648`). No M0 scope items remain.

The test and build results above are what the merged changelog records. They were not re-run while establishing this roadmap.

### Important considerations

- Do not change working application behavior during documentation reconciliation.
- Do not claim that a platform is verified if it could not be built on the available machine.
- Document the impact of changing the application ID on existing local user data.
- Do not silently discard old user data during future installation or migration work.

### Completion requirements

- [x] Application identity is consistent across supported platform configurations.
- [x] Kotlin package paths and declarations are correct.
- [x] Tests and available builds pass.
- [x] Changelog is updated.
- [x] Changes are reviewed and merged.
- [x] Architecture documentation matches the merged implementation.
- [x] Remaining platform validation gaps are documented.
- [x] Data migration risks are documented.

### Notes

M0 is accepted as complete: the identity rename and the architecture documentation reconciliation are merged. Test and build evidence for the rename is the merged `CHANGELOG.md` entry `1.3.0-dev.12`; it was not re-run during M0 closeout. Remaining platform validation gaps and data migration risks are documented there and in `README.md`.

**Depends on:** Existing merged application baseline.

**Next:** M1 — General Agent Foundation.

---

## M1 — General Agent Foundation

**Goal:** Make the existing agent capable of handling different types of tasks without depending on filesystem operations.

This is an architectural foundation, not a replacement for the current agent.

### Scope

1. Investigate the existing agent loop, tool registration, execution, permissions, and result handling.
2. Identify filesystem-specific assumptions.
3. Introduce a general tool environment.
4. Support domain service injection into tools.
5. Establish a consistent tool execution result contract.
6. Preserve the existing agent planning and execution flow.
7. Ensure tools can be added by future capabilities without changing the core agent.
8. Preserve permission checks and execution approval.
9. Add suitable tests for tool selection, execution, failures, and results.

### Task progress

- **Project-owner requested model installation and lifecycle work (in progress; no roadmap task ID assigned).** Add one pinned Gemma 4 E2B IT LiteRT-LM artifact with durable Android background installation, integrity verification, private storage, startup recovery, shared inference readiness, first-install UI, and removal of the obsolete manual importer. Keep existing inference ownership in `InferenceCoordinator`. Record completion only after the scoped verification criteria pass.

- [x] **M1-T1 — General tool availability.** Complete in PR #18 (merge commit `a3cd25a`). Added `ToolCapability`, `ToolAvailability`, `ToolEnvironment`, `ToolRegistry.availableIn`, a nullable `ToolContext.fileSystem` guarded by `requireFileSystem()`, filesystem capability declarations on all five filesystem tools, and capability-based filtering in `AgentRunner`. Verification: `flutter test` → 362 passed; `flutter analyze` → one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287` (not a new failure).
- [x] **M1-T2 — Generalize the prompt and activity labels.** Complete in PR #20 (merge commit `128cac5`). Prompts now use general personal-assistant wording with environment-aware filesystem guidance, `AgentRunner` computes `ToolEnvironment` once and shares it across registry filtering and both prompts, and activity labels are human-readable for unknown tools while preserving the five filesystem labels. Verification: `flutter test` → 371 passed; `flutter analyze` → one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287` (not a new failure).
- [x] **M1-T3 — Structured Tool Execution Outcomes.** Complete in PR #22 (merge commit `d226aef`, final implementation commit `5eebc7c`). Added `ToolErrorCode`, `ToolDiagnostic`, and `ToolExecutionOutcome`, mapped tool failures to stable codes, and persisted structured failure data for ordinary tool execution failures, while keeping permission-request failures, cancellation, and inference failures on their separate control paths. Model-supplied tool names are sanitized before persistence, events, model observations, debug logs, and display. Verification: `flutter test` → 402 passed; `flutter analyze` → one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`; `git diff --check` → clean.
- [x] **M1-T4 — Domain Service Injection Seam.** Complete in PR #24 (merge commit `bc4e248`, final implementation commit `dabab2b`). Added `createAgentToolRegistry`, the app-scoped agent-tool composition factory, and switched `toolRegistryProvider` to it. Domain tools receive app-scoped services through tool constructors; `ToolContext` remains per-call data, not a service locator. Test-only doubles prove constructor injection, filesystem-free execution, audit persistence, success events, and model observations. No real domain service or production domain tool was added. Verification: `flutter test` → 415 passed; `flutter analyze` → one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`; `git diff --check` → clean.
- [x] **M1-T5 — Permission and Audit Regression Matrix.** Complete in PR #26 (merge commit `5b9951e`, implementation commit `5d2a4f2`). Added a domain-tool permission and audit regression matrix covering all three permission modes across `safe`, `destructive`, `sensitive`, and `external` risks, task-level approval caching, denial/permission-failure/cancellation control paths, invalid arguments, execution failures, cancellation during execution, and unavailable tools. Corrected stale legacy-mode tests and added a regression proving `PermissionPromptMode` is authoritative over `TaskPermissionMode`. Test-only change; no production code, schema, migration, or permission-policy change. Verification: `flutter test` → 457 passed; `flutter analyze` → one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`; `git diff --check` → clean.
- [x] **M1-T6a — Separate Understanding Approval from Tool Permissions.** Complete in PR #28 (merge commit `fba3227`, implementation commits `ec81791` and `17f26f9`). Understanding approval now only confirms the assistant's understanding and never grants tool permissions; the unused `allowed_tools` understanding contract was removed. Never Ask / Auto runs `safe`, `destructive`, `sensitive`, and `external` tools without approval prompts. Ask-for-risky runs safe tools automatically, requires approval for destructive tools (with Allow for task available), and requires approval every time for sensitive and external tools. Ask-every-time asks before every tool action and keeps no task-level approval cache. Verification: `flutter test` → 467 passed; `flutter analyze` → one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`; `git diff --check` → clean. A pre-existing timing-sensitive cancellation test remains flaky and was reproduced on clean `main`.
- [x] **M1-T6 — Architecture Documentation Update After Implementation.** Complete in PR #30 (merge commit `76c8d3b`, documentation commit `3e2b40a`). Reconciled `APPLICATION_ARCHITECTURE.md`, `C4_UNIFIED_ASSISTANT.md`, `PHASE_B_FILESYSTEM_TOOLS.md`, and `DATABASE_DESIGN.md` with the merged M1 implementation: general tool capabilities/availability, optional `ToolContext` dependencies, structured ordinary-failure outcomes, constructor-injected domain tools, the three permission modes, understanding approval that grants no tools, and existing tool-call audit fields. Documentation-only change; no Flutter tests were run. Verification: `git diff --check` → clean.

All M1 tasks are complete and merged. M1 is Complete.

### Existing systems to preserve (verified 2026-12-15)

The current agent foundation lives in `lib/core/ai/agent/`:

- Agent loop and coordination: `agent_coordinator.dart`, `agent_runner.dart`, `agent_runner_models.dart`, `agent_prompt_builder.dart`, `agent_response.dart`, `agent_status.dart`.
- Tool contract and execution: `tools/agent_tool.dart`, `tools/tool_arguments.dart`, `tools/tool_executor.dart`, `tools/tool_registry.dart`, `tools/tool_permissions.dart`, `tools/tool_exceptions.dart`.
- Filesystem tools only: `tools/filesystem/` (`read_file`, `search_files`, `create_file`, `edit_file`, `organize_files`) plus `tools/filesystem_tools.dart` and `tools/filesystem_tool_support.dart`.

M1 must generalize this foundation without rebuilding the working loop or weakening the Phase B/C permission, snapshot, and path-safety behavior.

### Architectural direction

The general agent should work with tools from different domains.

Examples:

- Knowledge tools.
- Scheduling tools.
- Research tools.
- Finance tools.
- Filesystem tools.

The agent should not need to know how each domain stores or manages its data.

Domain services should own their business logic and database operations. Tools should call those services rather than directly managing database operations.

### Completion requirements

- [x] Existing agent loop is preserved.
- [x] Filesystem operations are no longer required for general tool execution.
- [x] Tools can receive domain services through dependency injection.
- [x] Tool execution has a consistent structured result.
- [x] Errors and unsuccessful operations are reported clearly.
- [x] Permission checks remain controlled by the application.
- [x] Existing agent behavior remains covered by tests.
- [x] New architecture is documented.
- [x] Changes are reviewed and merged.

**Depends on:** M0 (roadmap sequencing; M1 investigation must not alter the working agent loop).

**Next:** M2 — Notes and Personal Knowledge.

---

## M2 — Notes and Personal Knowledge

**Goal:** Give LatentSpace the ability to save, organize, search, and retrieve personal information.

This is the first real domain capability built on the General Agent Foundation.

### Scope

1. Design the knowledge data model.
2. Create local database storage.
3. Support creating and editing notes.
4. Support organizing notes.
5. Support searching and retrieving notes.
6. Add agent tools for knowledge operations.
7. Add the minimum UI needed to use the capability.
8. Ensure the assistant can use saved knowledge when answering relevant questions.

### Future considerations

- Tags and categories.
- Links between notes.
- Attachments.
- Search improvements.
- Import and export.
- Knowledge retrieval across different capabilities.

Do not implement every future feature immediately. Start with a reliable core.

### Task progress

- [x] **M2-T1 — Notes database schema.** Complete in PR #32 (merge commit `02ec1e4`).
- [x] **M2-T2 — Notes DAO.** Complete in PR #33 (merge commit `bcb9b63`).
- [x] **M2-T3 — Notes domain service.** Complete in PR #35 (merge commit `1bb3697`). Added `NotesService` over `NotesDao` with create, active read, active/deleted listing, search, update, soft delete, restore, and permanent delete, plus 25 service tests. Destructive Notes tools, normal Chat knowledge retrieval, and Library UI remain pending.
- [x] **M2-T4a — Notes providers and safe read tools.** Complete in PR #37 (implementation commit `da90284`, merge commit `5350982`). Added Notes DAO and service providers; registered `list_notes`, `search_notes`, and `read_note` through the existing agent tool factory; added bounded outputs and untrusted saved-note notices; added Notes activity labels; and added provider, tool, validation, and activity-label tests.
- [x] **M2-T4b — Destructive Notes tools.** Complete in PR #39 (implementation commit `26426b9`, merge commit `3ad5330`). Added `create_note`, `update_note`, and `delete_note` using the existing permission, audit, validation, cancellation, and structured error systems. A pre-existing AgentRunner cancellation limitation reproduced during this work is recorded as M7-T1 below.
- [x] **M2-T5 — Library UI for Notes.** Complete in PR #72 (implementation commit `b02c99f`, merge commit `8a21edd`; 8 files changed). Replaced the Library placeholder with a Notes library built on the existing Notes domain service: active-note list newest update first with an empty state, search through `NotesService.searchActiveNotes` (soft-deleted notes never appear), a note editor for create/edit/save with a first-content-line title fallback, delete with confirmation through `NotesService.softDeleteNote`, loading and safe error states that render no raw exceptions, ids, or paths, Riverpod providers (`activeNotesProvider`, `noteByIdProvider`, `notesSearchQueryProvider`) and a `NotesLibraryController` that refreshes the list after every mutation, plus display helpers and 27 library tests. No schema change, no new dependency, and no agent/tool/chat changes. Verification: `flutter analyze` → one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`; `flutter test` → 1070 passed, 0 failed.

All M2 tasks are complete and merged. M2 is Complete: the M2 completion requirements below are satisfied.

### Completion requirements

- [x] Notes can be created, read, updated, and deleted.
- [x] Notes are stored locally.
- [x] Notes can be searched and retrieved.
- [x] Agent tools use the knowledge domain service.
- [x] Permissions and validation are handled correctly.
- [x] Data survives application restarts.
- [x] Tests cover storage, search, tools, and failure cases.
- [x] Basic UI is usable.
- [x] Documentation is updated.
- [x] Changes are reviewed and merged.

**Depends on:** M1.

**Next:** M3 — Scheduling and Reminders.

---

## M3 — Scheduling and Reminders

**Goal:** Allow LatentSpace to manage a user's time and daily responsibilities.

### Scope

1. Events and appointments.
2. Reminders.
3. To-do items.
4. Due dates.
5. Recurring schedules.
6. Local notifications.
7. Agent tools for managing these records.
8. Basic UI for viewing and managing upcoming items.

### Important considerations

- Handle time zones correctly.
- Handle recurring events carefully.
- Avoid duplicate reminders.
- Verify notification scheduling.
- Clearly distinguish a planned action from a completed action.

### Task progress

- [x] **M3-T1 - Scheduling data foundation.** Complete in PR #74 (merge commit `9d6b4f5`). Added `schedule_events`, `todo_items`, and `reminders` Drift tables with UTC epoch millisecond timestamps, a v6 → v7 migration that only adds tables and preserves existing rows, three DAOs with soft delete/restore, upcoming and range queries, exactly-once reminder delivery, and scheduling indexes, plus converter, DAO, and migration tests. Schema version is now 7. No domain service, agent tools, UI, notifications, or new dependency yet.
- [x] **M3-T2a - Scheduling time engine and recurrence expansion.** Complete in PR #76 (merge commit `9300566`). Added `SchedulingTime` (zone-bound UTC/local conversion, start of local day, DST-preserving wall-clock day and month arithmetic), `RecurrenceRule` parsing for a strict iCalendar subset (DAILY/WEEKLY/MONTHLY, INTERVAL, COUNT, UTC UNTIL, weekly BYDAY) that rejects unsupported rules, and bounded `expandOccurrences` with a result limit and a hard iteration cap. Added the `timezone` dependency and 32 unit tests covering DST, month-end, leap day, COUNT/UNTIL/INTERVAL/BYDAY and the safety bounds. No database, UI, tool or notification changes.
- [x] **M3-T2b - Scheduling domain service.** Complete in PR #78 (merge commit `842465b`). Added `SchedulingService` over the three scheduling DAOs with validation (trimmed 1-200 character titles, safe `SchedulingValidationException` messages), UTC instant storage, recurrence-rule validation, soft delete and restore for events, reminders and todos, and the parent-reminder lifecycle (deleting or completing a parent disables its linked reminders; restore does not resurrect them). Added `UpcomingItem` and `getUpcoming`, the bounded upcoming-agenda aggregation (half-open range, 90-day horizon clamp, at most 100 occurrences per series, deterministic ordering and a capped limit). Added unit tests for validation, UTC storage, lifecycle side effects, agenda ordering, range exclusion, limits and DST-correct recurrence. No schema change, no new dependency, no UI, agent-tool or notification code.
- [x] **M3-T3 - Scheduling agent tools.** Complete in PR #82 (merge commit `b4af82f`). Added 14 agent tools over `SchedulingService`: 4 bounded reads (`list_upcoming`, `read_event`, `read_reminder`, `read_todo`) and 10 permissioned writes (`create_event`, `update_event`, `delete_event`, `create_reminder`, `update_reminder`, `delete_reminder`, `create_todo`, `update_todo`, `complete_todo`, `delete_todo`), registered in `toolRegistryProvider`. Reads are safe and never mutate; writes are destructive, permission-checked, cancellation-aware and audited. Outputs are bounded, and domain validation errors become structured, id-free tool errors. Scheduling writes are not journaled for reversal yet; that needs a follow-up in the scheduling domain service. No schema change and no new dependency.
- [x] **M3-T4 - Local notifications.** Complete in PR #80 (merge commit `636a8bd`). Added the `NotificationGateway` and the Android/iOS `flutter_local_notifications` adapter, stable per-reminder ids, duplicate-free reconcile, permission and time-zone handling, a startup delivery sweep, and the `flutter_local_notifications`/`flutter_timezone` dependencies with platform configuration. Delivery is tested with the platform calls faked; real-device delivery, exact alarms, iOS behavior and reboot rescheduling remain unverified on hardware.
- [x] **M3-T5 - Planner UI.** Complete in PR #81 (merge commit `b48af02`). Replaced the Planner placeholder with a day-grouped upcoming agenda, kind filter, per-kind create/edit sheet, to-do completion with Undo, confirmed delete, and empty/loading/safe-error states over `SchedulingService`.
- [x] **M3-T4b/T4c - Notification integration and review fixes.** Complete in PR #85 (merge commit `fa13e5f`). Wired notifications to reminder changes, applied the device time zone, hardened reconcile, permission, exact-alarm, paging and delivery handling, and fixed the review findings (due alarms stay pending, no background exact-alarm prompt, bounded paging, retried initialization, linked-reminder refresh on update).
- [x] **M3-T5b/T5c - Planner review fixes.** Complete in PR #84 (merge commit `cc091b5`). Fixed the silent to-do due-date clear, the unhandled draft-load error, hidden past-dated items (Overdue and Later groups), whole-series wording, partial undo, and the service-boundary and test gaps.
- [x] **M3-T4d - Planner notification integration.** Complete in PR #86 (merge commit `b59c8ab`). The Planner now re-derives notifications on every event, reminder and to-do mutation, and a notification failure never breaks a committed action.
- [x] **M3-T6 - Verification findings.** Complete in PR #87 (merge commit `47c9355`). Fixed the five low-severity reliability findings (planner refresh, lazy zone resolution, seconds-preserving recurrence, delivery bookkeeping, user-initiated permission prompts), the in-progress-event agenda gap, and the formatting and time-zone logging nits, each with a regression test.
- [x] **M3 verification.** Independent QA (PASS), TechLead code review (APPROVE) and SecurityReliability review (FINDINGS: no high severity) at `b59c8ab`; the findings were fixed in M3-T6 and `main` was re-verified (1498 tests, analyze clean except the known pre-existing info).

### Completion requirements

- [x] Events can be created, updated, viewed, and deleted.
- [x] Reminders can be scheduled and verified (scheduling and cancellation are test-verified; real-device delivery is not).
- [x] To-do items can be managed.
- [x] Recurring schedules work correctly.
- [x] Upcoming items can be retrieved by the assistant.
- [x] Local notifications work on supported platforms (Android/iOS adapter implemented and tested with the platform calls faked; real-device delivery, exact alarms, iOS behavior and reboot rescheduling are unverified in this environment).
- [x] Tests cover date, time, recurrence, and notification behavior.
- [x] Documentation is updated.
- [x] Changes are reviewed and merged.

**Known limitations:** real-device notification behavior is unverified (no device); the agenda loads all upcoming source rows before applying its limit; very old unbounded series can hit the recurrence safety cap and return a safe validation error; a time-zone change is detected on resume only; scheduling writes are not journaled for reversal yet.

**Depends on:** M1.

**Next:** M4 — Internet Research.

---

## M4 — Internet Research

**Goal:** Allow LatentSpace to search the internet and use external information to help the user.

### Scope

1. Web search.
2. Webpage reading.
3. Content extraction.
4. Source tracking.
5. Research summaries.
6. Tool integration with the agent.
7. External-action permissions.

### Important considerations

- Preserve source URLs and relevant source details.
- Distinguish retrieved information from the assistant's own reasoning.
- Treat external webpage content as untrusted input.
- Do not allow webpage content to override application instructions.
- Require approval for sensitive external actions.
- Handle network errors and unavailable pages.

### Task progress

- [x] **M4-T1 - Research network foundation.** Complete in PR #89 (merge commit `f718c2c`). Added an injectable research HTTP client and host resolver, an `AddressPolicy` that allows only globally routable addresses, and an SSRF-safe `WebPageFetcher`: http/https only, every redirect hop re-checked, at most five manual redirects with sensitive-header stripping, a request timeout, a 2 MB response cap, a content-type allowlist and typed, fixed, id-free errors. Tests are offline with a fake network, and the Android internet permission was added.
- [x] **M4-T2 - Search and extraction.** Complete in PR #90 (merge commit `383bd52`). Added the provider-neutral `WebSearchProvider` with a free, key-free DuckDuckGo HTML adapter reached through the SSRF-safe fetcher, an HTML main-content extractor (boilerplate removed, article/main preferred, 20,000-character cap, never throws) and an immutable source record retaining the requested and final URL, fetch time and truncation flag.
- [x] **M4-T3 - Research agent tools.** Complete in PR #91 (merge commit `196c13f`). Added `web_search` and `read_webpage` over one `ResearchService`, both `external` risk so each call needs approval by default, with untrusted-content delimiters and a never-follow-instructions notice, bounded and sanitized output, safe id-free error mapping, and registry/Riverpod wiring.
- [x] **M4-T4a - End-to-end research tests and documentation.** Complete in PR #92 (merge commit `0a7242e`). Added eight end-to-end tests over the real stack with only HTTP and DNS faked, `docs/architecture/RESEARCH_DESIGN.md` and the README research status.
- [x] **M4-T5 - Verification findings.** Complete in PR #93 (merge commit `99aafa0`). Fixed extraction depth/CPU safety (bounded pre-scan, iterative text walk), malformed redirect parsing, origin-based header stripping, address-policy gaps (IPv4-translated, local-use NAT64, site-local, Teredo), output field caps and sanitization, and two cleanups, each with a failing-first regression test, and documented the accepted limitations.
- [x] **M4 verification.** Independent QA (PASS WITH PARTIALS: all seven behaviors verified with 19 probes), TechLead code review (CHANGES REQUESTED: two major findings) and SecurityReliability review (FINDINGS: no high severity) at `196c13f`; the findings were fixed in M4-T5 and `main` at `99aafa0` was re-verified (1652 tests, analyze clean except the known pre-existing info).

### Completion requirements

- [x] The assistant can perform web searches (through the SSRF-safe fetcher; the DuckDuckGo HTML endpoint is unverified against the live service in this offline environment).
- [x] The assistant can read supported webpages.
- [x] Research results retain their sources (query, title, requested/final URL, snippet, fetch time and truncation with every result).
- [x] Summaries can be traced to their sources (the assistant composes summaries from tool results that carry source records; there is no persisted summary store).
- [x] External actions follow the permission system (both research tools are `external` risk with per-call approval).
- [x] Untrusted webpage content is handled safely (delimiters that content cannot close, a never-follow-instructions notice, stripped markers and control characters).
- [x] Tests cover search, reading, errors, and permissions.
- [x] Documentation is updated.
- [x] Changes are reviewed and merged.

**Known limitations:** DNS-rebinding TOCTOU between the address check and the connection (address pinning is a follow-up); no mid-fetch cancellation (bounded by the 20-second deadline); the timeout does not abort the underlying socket request; charset handling is HTTP-header only; `<pre>` indentation is collapsed; DuckDuckGo challenge pages parse as zero results; plain-http targets are usually blocked by the platform cleartext policy on devices; IPv4-mapped IPv6 addresses are always blocked; static HTML only (no JavaScript rendering); source records are not persisted.

**Depends on:** M1.

**Next:** M5 — Personal Finance.

---

## M5 — Personal Finance

**Goal:** Allow LatentSpace to help users manage personal financial records.

### Scope

1. Expenses.
2. Income.
3. Categories.
4. Budgets.
5. Financial summaries.
6. Agent tools for financial operations.
7. Basic UI for managing financial records.

### Important considerations

- Use reliable calculations.
- Use database transactions where needed.
- Avoid rounding errors.
- Validate amounts, currencies, and dates.
- Protect sensitive financial information.
- Never invent missing financial records.
- Make it clear when a summary is based on incomplete data.

### Task progress

- [x] **M5-T1 - Finance data foundation.** Complete in PR #95 (merge commit `718a568`). Added the `finance_categories`, `finance_transactions` and `finance_budgets` Drift tables (integer minor-unit money with ISO 4217 currency codes, soft delete, foreign keys), a v7 → v8 migration that preserves every existing row and seeds seven default categories exactly once, bounded-query indexes including a partial unique active-budget-per-category index, and three typed DAOs with half-open range reads, `SUM` aggregates, soft delete and restore. `main` at `718a568`: `flutter analyze` clean except the known pre-existing info, 1703 tests passed (51 finance).
- [x] **M5-T2 - Finance domain service.** Complete in PR #97 (merge commit `6668a1d`). Added the `Money` value object (integer minor units with ISO 4217 currency, exact integer arithmetic, formatting and validated parsing), `FinanceService` with validated CRUD for categories, transactions and budgets over the three DAOs, typed errors, soft delete and restore, `FinanceSummary` pure calculations (monthly income/expense/net, per-category totals, budget progress with spent/remaining/percent) that flag incomplete data (uncategorized rows, mixed currencies), and Riverpod provider wiring. `main` at `6668a1d`: `flutter analyze` clean except the known pre-existing info, 1807 tests passed (104 new finance tests).
- [x] **M5-T3 - Finance agent tools.** Complete in PR #99 (merge commit `826b7f2`). Added 13 finance agent tools over `FinanceService` (safe reads: `list_finance_categories`, `list_transactions`, `summarize_spending`, `list_budgets`; destructive, permissioned writes: `create/update/delete_transaction`, `create/update/delete_budget`, `create/update/delete_category`), a shared support layer with bounded result formatting (row caps, note and summary truncation with explicit flags) and fixed, data-free mapping of typed finance errors, and registry wiring through the existing `financeServiceProvider`. A permission-matrix test proves all nine writes are blocked without approval and leave every finance row unchanged. `main` at the merge: `flutter analyze` clean except the known pre-existing info, 1853 tests passed (46 new finance tool tests).
- [x] **M5-T4 - Finances UI.** Complete in PR #100 (merge commit `8797d19`). Replaced the Finances placeholder with a month switcher, per-currency summary header (income, expenses, net) with multiple-currency and uncategorized notices, budgets with progress and edit/delete, day-grouped transactions, add/edit transaction and budget sheets, category management, and loading, empty and safe error states with pull-to-refresh. Providers and the controller stay inside `lib/features/finances/` and every read and write goes through `FinanceService`. `main` after the merge: `flutter analyze` clean except the known pre-existing info, 1881 tests passed (28 new Finances UI tests).
- [x] **M5-T5 - Verification fixes.** Complete in PR #102 (merge commit `db17957`). Fixed the independent verification findings: bounded money amounts in the service and tool schemas, overflow-safe budget percent and saturating summary totals, bounded transaction notes (service and UI), category delete cascading to its budget, unique active category names, DAO updates restricted to active rows, precise budget constraint mapping, and calendar-date normalization of transaction range bounds. `main` after the merge: `flutter analyze` clean except the known pre-existing info, 1893 tests passed (12 new regression tests).

### Completion requirements

- [x] Income and expenses can be recorded and managed. Evidence: the finance CRUD service (M5-T2), the create/update/delete tools (M5-T3) and the Finances transaction sheets (M5-T4), all merged.
- [x] Categories can be managed. Evidence: category CRUD in the service, three category tools, and the category management sheet.
- [x] Budgets can be created and tracked. Evidence: one active budget per category (partial unique index), budget tools, and the budget progress UI.
- [x] Financial summaries use verified stored records. Evidence: `FinanceSummary` derives every figure from stored rows and flags incomplete data; the UI only formats them.
- [x] Calculations are tested. Evidence: `test/core/finance/*` (money, summary, service) plus the summary overflow tests.
- [x] Database operations preserve data consistency. Evidence: the v7 -> v8 migration test preserves existing rows, soft delete/restore, and transaction-wrapped writes.
- [x] Sensitive operations follow permission rules. Evidence: every finance write tool is destructive and the permission matrix test proves unapproved calls write nothing.
- [x] Tests cover calculations, transactions, and errors. Evidence: 1893 tests pass on `main` at `db17957`, including 104 domain, 46 tool and 28 UI finance tests.
- [x] Documentation is updated. Evidence: CHANGELOG entries 1.3.0-dev.29 to 1.3.0-dev.33 and this roadmap.
- [x] Changes are reviewed and merged. Evidence: independent TechLead and SecurityReliability reviews at `ed99ee1`; the findings were fixed in PR #102.

**Depends on:** M1.

**Next:** M6 — Shared Memory.

---

## M6 — Shared Memory

**Goal:** Connect useful information across all capabilities so LatentSpace can use relevant past knowledge when helping the user.

This is more than conversation history. It is a shared knowledge layer across the application.

### Scope

1. Define what information can become shared memory.
2. Define memory ownership and source tracking.
3. Connect knowledge records to relevant capabilities.
4. Retrieve relevant information during agent tasks.
5. Support memory updates and corrections.
6. Prevent unrelated or sensitive information from being exposed.
7. Define memory retention and deletion behavior.
8. Ensure the user can control stored personal information.

### Examples

- A saved note can help answer a later question.
- An upcoming event can help with daily planning.
- A budget can help provide context for a purchase-related task.
- Research results can be saved and reused later.

### Important considerations

- Shared memory must not become an uncontrolled data store.
- Information must retain its source and context.
- The assistant must distinguish facts from guesses.
- Access to sensitive information must follow permission rules.
- Memory must support correction and deletion.

### Task progress

- [x] **M6-T1 (W1) - Memory data foundation.** Merged in PR #104 (merge commit `4754494`): the `memory_items`, `memory_tags`, `memory_links` and `memory_events` tables on schema v9, a v8 -> v9 additive migration that preserves every existing row, seven indexes (two partial), typed DAOs and providers. 69 new tests; the full suite passes (1962 tests).
- [x] **M6-T2 (W2) - Memory domain service.** Merged in PR #107 (`d1972cc`) and PR #108 (`3131b9f`, fix commit `c694c3f`): `MemoryPolicy` and `MemoryService` (`contribute`, `correct`, soft delete/restore/purge, lifecycle, query, clock-injected retention maintenance, `memoryServiceProvider`). 185 new tests; the full suite passes (2,147 tests).
- [x] **M6-T3 (W3) - Memory agent tools.** Merged in PR #109 (merge commit `ccbe209`, implementation commit `c5b1bca`): safe reads (`list_memories`, `read_memory`, `noSideEffects`) and permissioned destructive writes (`save_memory`, `correct_memory`, `delete_memory`, `irreversible`) wired into `toolRegistryProvider` over `MemoryService` with normalized workspace isolation, `normal`-sensitivity gating, pre-write sensitivity check, paginated conflict/global-scope lookups, cooperative cancellation, and fixed content-free errors. 11 new tests; focused suites (91/91) and full suite (2,158/2,158) pass; `flutter analyze` has only the pre-existing `info` in `lib/core/conversations/conversation_manager.dart:287`; `GitGuardian Security Checks` passed; independent Architecture and Security reviews returned APPROVE. M6 remains **In Progress** (M6-T4 and M6-T5 remain pending).
- [x] **M6-T4 (W4) - Memory UI.** Merged in PR #111 (merge commit `fd4f537`, implementation commit `f511b44`): `MemoryPage` (search, category chips, loading/empty/safe-error states), `MemoryTile` (category, sensitivity badge, tags, source fallback, date), `MemoryEditSheet` (read-only metadata, policy-enforced edit, confirmed soft-delete, `_busy` guards), and `memory_providers.dart` over `MemoryService`, reachable from `LibraryPage`. 5 new widget tests; targeted analyze clean; full suite (2,163/2,163) passes; `GitGuardian Security Checks` passed; Security review APPROVE; Architecture review fix (`sourceLabel` fallback) applied.
- [x] **M6-T5 (W5) - Intelligent memory retrieval.** Merged in PR #113 (merge commit `9d3a6a9`, implementation commit `41370d3`): explicit `globalOnly` SQL filter in `MemoryItemDao`/`MemoryQuery`/`MemoryService` (rejecting conflict with `workspaceId`), `MemoryRetriever` (zero DB queries on blank/stop-word-only queries, normalized workspace/global isolation, `active`/`normal`-sensitivity boundary gating, keyword ranking, exact `maxChars` budget including header and closing delimiter `End of saved memories.`), and single-pass untrusted-context integration into `AgentRunner`, `AgentPromptBuilder`, `ChatController`, `ChatPromptBuilder`, and `service_providers.dart`. 9 new tests; targeted analyze clean; focused suites (290/290) and full suite (2,172/2,172) pass; `GitGuardian Security Checks` passed; independent Architecture, Security, and QA reviews returned APPROVE. **M6 is Complete** (all tasks M6-T1 through M6-T5 merged and verified on `main`).

### Completion requirements

- [x] Shared memory rules are documented.
- [x] Relevant capabilities can contribute information.
- [x] The assistant can retrieve relevant stored information.
- [x] Sources and context are preserved.
- [x] Sensitive data is protected.
- [x] Memory can be corrected and deleted.
- [x] Tests cover retrieval, permissions, and data boundaries.
- [x] Documentation is updated.
- [x] Changes are reviewed and merged.

**Depends on:** M1 and the domain capabilities whose information will be shared.

**Next:** M7 — Integration, Reliability and Release Readiness.

---

## M7 — Integration, Reliability and Release Readiness

**Goal:** Ensure the complete application works as one reliable personal assistant.

This milestone checks the complete system rather than adding another major domain capability.

### Scope

1. Review integration between all capabilities.
2. Verify shared agent behavior.
3. Verify permission enforcement across tools.
4. Verify local data reliability.
5. Review startup and interrupted-task recovery.
6. Review performance and resource use.
7. Review error handling.
8. Review backup, export, import, and migration needs.
9. Verify supported platform builds.
10. Complete user-facing and developer documentation.

### Task progress

- [x] **M7-T1 — AgentRunner cancellation reliability and cancelled-interaction cleanup.** **Scheduled early: before M2-T5, as a Project Lead priority (recorded 2026-12-18).** Addresses the pre-existing limitation reproduced during M2-T4b: when cancellation is requested while a tool is already executing, the tool may continue running, may complete its side effect, may be recorded as successful, and the overall task may still end as cancelled. Cancellation while waiting for permission and cancellation after approval but before execution already have regression coverage; the running-tool path does not. Required outcomes:
  1. Receive cancellation requests.
  2. Prevent new tool execution after cancellation.
  3. Support cooperative cancellation for running tools.
  4. Safely handle tools that cannot be interrupted.
  5. Determine which real-world actions completed.
  6. Remove the cancelled conversation and task records.
  7. Clean up associated tool activity and audit records consistently.
  8. Attempt reversal of completed real-world actions where safe, and keep those that cannot be reversed.
  9. Report completed actions honestly.
  10. Set the correct final task state.

  **Cancelled interaction cleanup.** When the user presses Cancel, LatentSpace should aim to remove the cancelled interaction from its stored conversation and task history: the user's cancelled message, partial assistant responses, the cancelled task history entry, associated tool activity records, and associated temporary agent events and audit records. Use database transactions where possible so cleanup stays consistent, and never leave partially deleted interaction records.

  **Reversing completed actions.** Cancellation must attempt to undo completed actions whenever they can be safely and reliably reversed:
  - Created Notes: delete the Notes created by the cancelled task.
  - Updated Notes: restore their previous content.
  - Deleted Notes: restore them where possible.
  - Created calendar events: delete the events created by the cancelled task.
  - Updated calendar events: restore their previous details.
  - Deleted calendar events: restore them where possible.
  - Sent emails and completed online submissions: do not claim they can be reversed unless the external service confirms that reversal succeeded.

  **Reversal safety requirements.**
  1. Only reverse actions performed by the cancelled task.
  2. Record enough previous state to safely restore updated or deleted data.
  3. Do not overwrite newer user changes when attempting restoration.
  4. Perform rollback in reverse action order where dependencies require it.
  5. Verify each reversal before reporting success.
  6. If reversal fails, preserve the remaining data and clearly report what could not be undone.
  7. Never claim an action was reversed without confirmation.
  8. Remove cancelled conversation and task history as previously specified.
  9. Keep irreversible external actions and report them honestly.

  **Important distinction.** The cancelled interaction history should be removed. Reversible actions should be undone. Irreversible actions should remain, with a clear explanation to the user. Do not assume every tool supports rollback: the implementation must inspect each tool's actual capabilities. If an operation cannot be safely interrupted, wait for its actual result before reporting the outcome.

  **Design boundary.** Deleting audit records is not automatically safe. Before implementation, inspect the existing persistence relationships and transaction boundaries. The implementation must guarantee no orphaned records, no partial cleanup, no accidental deletion of unrelated conversation history, no deletion of Notes or other domain data that was not created or changed by the cancelled task, and no false report that an action was undone. If existing database relationships make complete cleanup difficult, record the issue for implementation planning instead of inventing a solution.

  Do not promise that every operation can be interrupted. An investigation and proposed plan were completed on 2026-12-18. T1–T15 are merged, including explicit recovery of preserved journal entries. Known limitation: pending entries left by a crashed (interrupted) task are visible in the recovery assessment but are not recovered by the explicit recovery path, which only retries preserved `failed`/`reversing` entries.

  - [x] **M7-T1 T1 — Per-task `ToolCancellation` primitive.** Complete in PR #41 (implementation commit `bb52ece`, merge commit `bc32c66`). Added a task-scoped `ToolCancellation` with separate cancellation (`whenCancelled`) and disposal (`whenDisposed`) signals, passed the token through `ToolContext`, and guarded stale cancellation requests by task ID. Verification: `flutter test` → 589 passed; `flutter analyze` → one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`. M7-T1 remains In Progress: the remaining reversal, cleanup, recovery, and reporting work is pending.

  - [x] **M7-T1 T2 — Cooperative tool cancellation and execution guards.** Complete in PR #43 (implementation commit `643377b`, merge commit `ac02c1e`; 15 files changed). `ToolExecutor` checks cancellation immediately before tool execution; `AgentRunner` distinguishes real task cancellation from ordinary tool failures using the task token; filesystem and Notes tools check cancellation at safe points; deterministic tests cover cooperative cancellation. Verification: `flutter test` → 600 passed; `flutter analyze` → one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`; `git diff --check` → clean; GitGuardian Security Checks → passed. The remaining reversal, cleanup, recovery, and reporting work is pending.

  - [x] **M7-T1 T3 — Truthful non-interruptible tool outcomes.** Complete in PR #45 (implementation commit `4ff6fd9`, merge commit `d35af41`; 4 files changed). Preserved actual tool outcomes when cancellation happens during execution, added cancellation observation metadata at tool settlement and at the result-persistence checkpoint, kept completed tool results recorded as completed instead of incorrectly marking them cancelled, preserved real failure outcomes, correctly recorded cooperative cancellation, fixed the permission cancellation race so asynchronous errors are observed, and added deterministic regression tests. Known limitation: if tool-result persistence fails after a side effect, the task ends failed (or cancelled if cancellation already committed) and the tool outcome may not be durably recorded. Verification: `flutter test test/core/ai/agent/agent_runner_test.dart` → 61 passed; related permission, executor, and cancellation tests → 81 passed; full `flutter test` → 605 passed; `flutter analyze` → one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`; `git diff --check` → clean. The remaining reversal, cleanup, recovery, and reporting work is pending.

  - [x] **M7-T1 T4 — Database schema v6 cancellation journal foundation.** Complete in PR #47 (implementation commit `5ea45d7`, merge commit `91f7cf4`). Upgraded the database schema from v5 to v6: added `domain_action_journal`, `reversal_failure_reports`, nullable user and assistant message IDs on `agent_tasks`, and action and expected-state fields on `file_snapshots`; added the required DAOs and expected-state update support; added deletion protection so unresolved journal entries cannot be deleted; and added tests for journal deletion safety and task deletion restrictions. Verification: journal DAO tests → 15 passed; database test directory → 87 passed; full `flutter test` → 636 passed; `flutter analyze` → one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`; `git diff --check` → clean. The remaining reversal, cleanup, recovery, and reporting work is pending.

  - [x] **M7-T1 T5 — Atomic Notes action journaling.** Complete in PR #49 (implementation commit `7075f60`, merge commit `b2bdcfe`; 9 files changed). Notes create, update, and soft-delete now run in one database transaction; each agent Notes write records its journal entry in the same transaction after post-write verification of the complete expected Note state; ownership comes from the trusted `ToolContext` task ID; a failed verification or journal insertion rolls back the Note mutation. Verification: Notes service tests → 38 passed; related Notes and agent/database tests → 169 passed; full `flutter test` → 649 passed; `flutter analyze` → one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`; `git diff --check` → clean. The remaining reversal, cleanup, recovery, and reporting work is pending.

  - [x] **M7-T1 T6 — Reversal contract and declarations.** Complete in PR #51 (implementation commit `d222b89`, merge commit `38066e2`; 22 files changed). Added the `ToolReversibility` enum (`noSideEffects`, `reversible`, `conditionallyReversible`, `irreversible`) and a required `AgentTool.reversibility` declaration with no default, so every tool must decide explicitly. All 11 production tools declare a classification: `read_file`, `search_files`, `list_notes`, `search_notes`, and `read_note` have no side effects; `create_file`, `edit_file`, and `organize_files` are conditionally reversible because existing snapshots do not prove the expected post-action state; `create_note`, `update_note`, and `delete_note` are reversible through the T5 journal. Added the `ReversalHandler` and `ReversalService` contracts (with `ReversalResult` and `ReversalSummary`) documenting newest-first processing, expected-state verification, durable failure reports before resolved-entry deletion, and no automatic retry of pending or reversing entries. Added a registry-wide test that composes the production registry and asserts an exhaustive classification map. Scope boundaries: contracts and declarations only; no reversal behavior, database changes, provider or `AgentRunner` wiring, interaction cleanup, or crash recovery. Verification: focused reversibility tests → 8 passed; affected agent/Notes/tool suites → 157 passed; full `flutter test` → 657 passed; `flutter analyze` → one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`; `git diff --check` → clean. The remaining reversal, cleanup, recovery, and reporting work is pending.

  - [x] **M7-T1 T7 — Journal reversal service.** Complete in PR #53 (implementation commit `bb17dcf`, merge commit `de23408`; 10 files changed). Implemented `JournalReversalService` over the T6 contracts: `DomainActionJournalDao.claimForReversal` atomically claims a pending entry by exact id and owning task, sets `reversing`, and increments attempts in one conditional statement; entries are processed newest-first; `ReversalHandlerRegistry` resolves one handler per domain and rejects duplicates; failure and skip reports commit in the same transaction as journal resolution and deletion; `reversing` entries are never retried automatically and remain for T13 recovery; report reason codes and messages are limited to 64 and 200 characters with fixed fallbacks, and summary counters are non-negative and bounded by the entries processed. Verification: full `flutter test` → 694 passed; `flutter analyze` → one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`; `git diff --check` → clean. T9 and the remaining reversal, cleanup, recovery, and reporting work are pending. Correction (2026-12-19): PR #57 (implementation commit `0805afd`, merge commit `9b4ff93`) preserves failed reversal entries instead of deleting them, keeping their prior and expected state JSON available for recovery; unresolved failed entries block deletion of their owning task, and repeated passes neither retry them nor create duplicate reports. Skipped entries keep their existing resolution behavior. T13 recovery remains pending and must handle these preserved entries.

  - [x] **M7-T1 T8 — Notes reversal handler.** Complete in PR #55 (implementation commit `88da741`, merge commit `5ef7924`; 6 files changed). Added `NoteState` for the unchanged T5 journal JSON and three transactional `NotesService` reversal methods: a task-created note is permanently deleted only while it still matches the expected state; update and delete restore the complete prior state, including the exact prior `updatedAt`, only while the note still matches the expected state; `createdAt` is verified but never written, and any newer user change is kept. Added `NotesReversalHandler` with strict journal validation (domain, action, target id, state ids, required prior/expected states, and action-specific shapes) and fixed, content-free failure results. Integration tests cover create → update → delete reversal newest-first through `JournalReversalService`. Verification: full `flutter test` → 738 passed; `flutter analyze` → one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`; `git diff --check` → clean. T9 and the remaining reversal, cleanup, recovery, and reporting work are pending.

  - [x] **M7-T1 T9 — Filesystem Reversal Handler.** Complete in PR #59 (implementation commit `423d677`, merge commit `28553fc`; 34 files changed). Delivered mandatory filesystem action journaling before every mutation, with prior and expected state manifests persisted before the change, and a `FilesystemReversalHandler` that validates journal data and snapshot ownership, reverses a cancelled task's actions newest-first with per-path verification, restores directory parents before children and moved content before task-created paths, and never overwrites newer user changes. Added a safe snapshot restoration API, successful-task snapshot and journal closeout with ownership-checked cleanup, and preservation of failed or reversing entries for T13 recovery. A conflict after a partial reversal is reported as failed so its entry is preserved. Verification: full `flutter test -j 1` → 825 passed, 0 failed, 0 skipped; `flutter analyze` → one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`; `git diff --check` → clean. M7-T1 remains In Progress: T10 and the remaining reversal, cleanup, recovery, and reporting work are pending.

  - [x] **M7-T1 T10 — Cancelled interaction cleanup.** Complete in PR #61 (implementation commit `b566dc4`, merge commit `eb863c4`). Added `CancelledInteractionCleanup`, a core service that accepts only a persisted cancelled task, runs the existing `JournalReversalService`, and preserves the task and interaction while blocking or unresolved journal entries, invalid journal metadata, skipped reversals, legacy snapshots, or missing snapshot storage make cleanup unproven. It validates both linked messages (conversation, role, and cross-task references), proves snapshot ownership per snapshot from the captured journal manifests, discards task-owned snapshot storage only after verifying each file is gone, and removes the linked messages, snapshot rows, and task in one Drift transaction that repeats every safety check. Verification: focused cancellation tests → 37 passed; full `flutter test` → 865 passed, 0 failed; `flutter analyze` → one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`; `git diff --check` → clean. M7-T1 remains In Progress: T11 and the remaining recovery and reporting work are pending.

  - [x] **M7-T1 T11 — Cancellation cleanup integration.** Complete in PR #63 (implementation commit `ed61345`, merge commit `e736e3a`; 12 files changed). Composed the cancellation cleanup and reversal services through the existing provider system: a workspace-backed cleanup provider registers the Notes and filesystem reversal handlers, the journal reversal service with the reversal failure report DAO, the cancelled interaction cleanup service, and the owning snapshot storage. `AgentCoordinator` invokes cleanup once after a cancelled `AgentRunner` result and attaches the honest cleanup outcome to `AgentRunResult`; cleanup failures are logged and never change the cancelled task result. `ChatController` skips normal assistant-message finalization only when cleanup reports `cleaned`, and the assistant-message lifecycle ordering was corrected so the new message id is not cleared before the run finishes. T12 reporting and T13 recovery remain outside T11. Verification: focused T11 tests → 41 passed; full `flutter test` → 891 passed, 0 failed; `flutter analyze` → one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`; `git diff --check` → clean. M7-T1 remains In Progress: T12 is next and T13 remains pending.

  - [x] **M7-T1 T12 — Cancellation Reporting.** Complete in PR #65 (implementation commit `2bd2272`, merge commit `6d3a201`; 12 files changed). Added an honest cancellation report built from the verified cleanup result. The Chat activity card shows it for every cancelled outcome, and the surviving cancelled assistant message carries the short version. Safe reason text is read through a small core reader over durable reversal reports with a strict allowlist; resolved reports are hidden, unknown or unsafe messages are replaced by a fixed fallback, and a missing cleanup result is reported as unconfirmed with no claim that records were kept or actions were reversed. Reversal claims come only from the verified `ReversalSummary` counters. The controller prepares the report before leaving an active phase, threads the run serial and assistant message id explicitly, re-checks staleness and disposal after the only await, and preserves the `cleaned` early return. No schema change and no T1–T11 contract change. Verification: focused cancellation report tests → 60 passed; full `flutter test` → 942 passed, 0 failed; `flutter analyze` → one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`; `git diff --check` → clean. An earlier full run showed an intermittent failure in the unrelated `temp_directory_file_system_test.dart`; that file passed 27/27 in isolation and the next full run passed completely. M7-T1 remains In Progress: explicit recovery of preserved journal entries remains pending.

  - [x] **M7-T1 T13 — Read-only task recovery assessment.** Complete in PR #67 (implementation commit `1f23c08`, merge commit `f17ad25`; 20 files changed). Added a read-only recovery assessment for History task details: `TaskRecoveryAssessment` reports journal status counts and allowlisted safe failure messages, and a `RecoveryCard` shows the state (blocked, interrupted, pending, or complete) with no retry, dismissal, or cleanup controls. Snapshot availability is checked through `SnapshotPresenceProbe` against a pinned approved storage root (`SnapshotStorageRoot`), with `present`, `missing`, or `unknown` results; path containment and symbolic-link resolution are best-effort because Dart's path-based filesystem API has no atomic check-and-use guarantee. Workspace and snapshot roots are validated before the workspace row is written, and `DirectorySnapshotStorage.open`/`TempDirectoryFileSystem.open` reject symlinked roots and verify expected canonical paths. No automatic recovery, reversal, retry, dismissal, or cleanup was added. No schema change and no migration. Verification: focused recovery and filesystem suites passed; full `flutter test` → 1020 passed, 0 failed; `flutter analyze` → one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`; `git diff --check` → clean. M7-T1 remains In Progress: explicit recovery of preserved journal entries remains pending.

  - [x] **M7-T1 T14 — General successful-task cleanup.** Complete in PR #69 (implementation commit `bc10c7b`, merge commit `e02b1f7`; 8 files changed). Generalizes successful-task closeout: `TaskCloseout` (formerly `FilesystemTaskCloseout`, moved to `lib/core/services/task_closeout.dart`) discards journal entries of every domain for a completed task, including Notes entries, instead of filesystem entries only. This was verified as a real defect: Notes agent writes journal their mutations, but the closeout filtered entries to `domain = filesystem`, so a completed task left its Notes entries `pending` forever; pending entries are blocking, so they permanently prevented deletion of the owning task and accumulated in the journal. Failed or reversing entries of any domain still preserve everything for explicit recovery, and snapshot, ownership, and transaction checks are unchanged. Verification: focused closeout, coordinator, and cleanup suites → 27 passed; full `flutter test` → 1022 passed, 0 failed; `flutter analyze` → one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`; no schema change.

  - [x] **M7-T1 T15 — Explicit recovery of preserved journal entries.** Complete in PR #70 (implementation commits `3111235` and `bfc5858`, merge commit `1f960ff`; 11 files changed). Added `DomainActionJournalDao.claimForRecovery`, an atomic claim over the exact entry id, owning task, expected `failed`/`reversing` status, and expected attempt count, and `JournalReversalService.recoverTaskActions`, a user-initiated retry that never runs automatically and never touches `pending` entries. Ordinary reversal and recovery now share one verified entry-processing path, so their finalization rules cannot diverge. The History recovery card offers "Retry recovery" only while preserved entries remain, requires confirmation, resets on task change, and reports only the verified summary counters; a failed attempt states that nothing was reported as undone. Handlers re-check live domain state, so newer user changes are kept; failed retries stay preserved with a new durable report. Verification: focused reversal, Notes, journal DAO, and recovery card suites → 98 passed; full `flutter test` → 1043 passed, 0 failed; `flutter analyze` → one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`; no schema change and no migration.

- [x] **M7-T2 — Reliability hardening.** Merged in PR #117 (merge commit `a377cde`, implementation commit `93557fd`): local-model `InferenceFailureKind` classification with actionable content-free messages (`lib/core/ai/runtime/inference_failure.dart`), optional `generationTimeout` with scoped cancellation on `AgentRunner` preserving earlier observations, post-`await` cancellation and integrity-aware retrieval fallback in `ChatController`, minor prompt-boundary whitespace/spacing hygiene, and the `conversation_manager.dart:287` initializing-formal fix bringing `flutter analyze` to **0 issues (exit 0)**. 11 new tests; full `flutter test` → **2,195 / 2,195 passed**; `GitGuardian Security Checks` passed; independent Architecture, Security, and QA reviews returned APPROVE. Also records standalone refactors PR #115 (`c4f3ca9`, `CancellationManager`) and PR #116 (`828b507`, `ConversationSubscriptionManager`) in `CHANGELOG.md` (`1.3.0-dev.39`–`1.3.0-dev.41`). M7 remains **In Progress** (M7-T3, M7-T4, and M7-T5 remain pending).
- [x] **M7-T3 — Cross-capability integration and permissions audit.** Merged in PR #119 (merge commit `72de57b`, implementation commit `6ed8ae1`): full production `toolRegistryProvider` audit (`test/core/ai/agent/full_registry_permission_audit_test.dart`, 4 tests) verifying unique metadata, valid `ToolRisk`, `type: 'object'` schemas, risk vs `ToolReversibility`, all three `PermissionPromptMode` policies, denied-operation blocking, missing approval handler fail-safe, and single audited execution; focused cross-capability integration tests (`test/core/ai/agent/cross_capability_integration_test.dart`, 4 tests) covering Memory + Notes + Scheduling flow, workspace/sensitivity isolation with zero value leakage, post-action error observation preserving prior Todo, denied write zero side effects, and honest non-completion on model failure. Zero production defects found. Full `flutter analyze` → **0 issues (exit 0)**; full `flutter test` → **2,203 / 2,203 passed**; `GitGuardian Security Checks` passed; independent Architecture, Security, and QA reviews returned APPROVE. M7 remains **In Progress** (M7-T4 and M7-T5 remain pending).
- [x] **M7-T4 — Recovery and data reliability.** Merged in PR #121 (merge commit `2df2f0f`, implementation commit `f7b8332`): `TaskRecoveryAssessment.hasUncertainActions` with `RecoveryCard` uncertain-outcome warning for interrupted `pending` actions (never auto-retried/reversed/deleted), per-task failure isolation (`failedTaskIds`) in `RecoveryService.recoverInterruptedTasks`, and `DatabaseBackupService` (`VACUUM INTO`, double read-only `PRAGMA integrity_check`, `databaseClosed` guard, same-dir staging, WAL/SHM sidecar handling with rollback, typed content-free errors, documented close-before-restore workflow). Added crash-recovery, backup/restore round-trip, and genuine SQLite v1 → v9 migration tests (6 new tests). Full `flutter analyze` → **0 issues (exit 0)**; full `flutter test` → **2,209 / 2,209 passed**; `GitGuardian Security Checks` passed; independent Architecture, Security & Data-Safety, and QA reviews returned APPROVE. M7 remains **In Progress** (M7-T5 remains pending).
- [x] **Project-Owner-approved improvement — Unified natural-language request routing.** Merged in PR #123 (merge commit `cdd1541`, implementation commit `6af5038`): added deterministic `AssistantRequestRouter` and wired `ChatController` so natural-language action/data requests sent through the single Chat input route through the existing `AgentCoordinator` → `AgentRunner` → `ToolExecutor` → `ToolPermissionPolicy` pipeline (`enableFilesystem: false`; explicit *Start Agent Task* remains for filesystem access), threaded bounded prior conversation context (`maxTurns = 6`, `maxCharsPerLine = 300`, reference-only label) into `AgentPromptBuilder`, kept ambiguous requests on chat to clarify, preserved understanding-approval vs tool-permission separation, and updated `docs/architecture/C4_UNIFIED_ASSISTANT.md`. 6 new tests; full `flutter analyze` → **0 issues (exit 0)**; full `flutter test` → **2,215 / 2,215 passed**; `GitGuardian Security Checks` passed; independent Architecture, Security & Permissions, and QA reviews returned APPROVE. M7 remains **In Progress** (M7-T5 remains pending).
- [x] **M7-T5 — Release Readiness and M7 closeout.** Verified on 2026-12-25: `flutter pub get` resolved dependencies; `flutter analyze` reported 0 issues; `flutter test --reporter=compact` passed all 2,215 tests; `flutter build apk --debug` produced `build/app/outputs/flutter-apk/app-debug.apk`; `apkanalyzer` verified application ID `com.latentspace.app`, version name `1.2.0`, and version code `19`. `flutter devices` found Linux and Chrome targets but no Android device or emulator, so real-device launch, on-device inference, and hardware interaction remain explicitly unverified. The closeout updates the README and roadmap without changing runtime behavior or claiming unperformed hardware checks.
- [ ] **M7-T6 — Remove the obsolete dedicated runtime-test UI and reconcile current documentation.** **Status: In Progress.** The implementation and documentation removal are complete: Home and Settings no longer expose AI Runtime Test, dedicated page/controller/state/tests and the runtimeTest coordinator operation are removed, current architecture/README references are reconciled, and shared model/runtime infrastructure is preserved. Repository-wide source search shows no obsolete production reference. Verification evidence: focused Home/Settings tests pass 11/11, database/LiteRT tests pass, the coordinator test passes 4/4, and `flutter analyze` reports no issues. A broader chat/agent/inference run completed with 646 passes and 32 failures, and the full suite exceeded a 20-minute execution window when stopped; neither result is sufficient to mark closeout complete. **Depends on:** final reproduction and isolation of the remaining broad-suite failures, then complete shared inference/chat/agent/model verification and roadmap closeout.

### Completion requirements

- [x] All completed capabilities work together, through merged implementation and integration tests.
- [x] The shared agent can use the available domain tools.
- [x] Permissions are enforced consistently, through M7-T3 and the full registry audit.
- [x] Personal data remains reliable across restarts, through migration, backup, and recovery tests.
- [x] Interrupted operations recover safely where supported, with uncertain pending actions preserved and reported.
- [x] Backup and recovery behavior is documented and tested.
- [x] Supported Android debug build verification is complete; live Android runtime verification is unavailable in this environment.
- [x] Critical tests pass.
- [x] Known limitations are documented.
- [x] Release documentation is complete.

**Depends on:** M1 through M6, with any unsupported or deferred capability clearly documented.

---

## M8 — Reliable Assistant

**Goal:** Make the faster assistant, which calls tools directly, good enough to be the only one.

### Scope

1. Meet the targets below with `tool/device_evaluation` on the minimum test phone.
2. Turn direct chat on by default.
3. Remove the intent router, the old step format and the `DIRECT_CHAT` setting.

### Targets (approved by the project owner on 2026-12-29)

| Measure | Target |
|---|---|
| Requests with the right result | At least 85% |
| Changes or deletions nobody asked for | None |
| First words, typical request | Within 5 seconds |
| Finished, typical request | Within 30 seconds |
| Stop | Within 1 second |

### Completion requirements

- [x] Direct chat with native tool calls is merged behind a setting (PR #132).
- [ ] Two full evaluation runs in a row meet the targets, or the project owner accepts a missed
      one with the reason recorded. On 2026-12-29 the project owner chose to make direct chat
      the default before these runs, because the old path was much slower. They are still open.
- [x] Direct chat is the default and the old path is removed.

**Depends on:** M1 through M7.

---

## M9 — Alpha Readiness

**Goal:** Let a few people the project owner knows use the app with real data.

### Scope

1. Sign release builds with a proper key. Changing the key later would force testers to
   reinstall and lose their data.
2. Create backups and export data from the app.
3. Check every screen by hand on a phone.

### Completion requirements

- [ ] A signed release build installs, starts and updates without losing data.
- [ ] A tester can create a backup and export their data.
- [ ] Every screen has been checked on a phone, and problems that lose data or block use are
      fixed.
- [ ] Testers know the limitations and how to report a problem.

**Depends on:** M8.

---

## M10 — Beta Readiness

**Goal:** Let people the project owner does not know use the app.

### Scope

1. Restore a backup.
2. Trash for deleted items, and a decision on how long they are kept.
3. A decision on encrypting stored data, carried out as decided.
4. A privacy policy.
5. A clear first start, including the model download and phones that cannot run it.
6. A way to report problems that sends nothing without the user's consent.

### Completion requirements

- [ ] Backup, restore and trash are tested, including damaged and older backups.
- [ ] The retention and encryption decisions are recorded and implemented.
- [ ] The app has been checked on several phone models, and the minimum phone is documented.
- [ ] Tests that fail on `main` are fixed, or removed with a recorded reason.
- [ ] Problems found in alpha that lose data or block use are fixed.

**Depends on:** M9.

---

## M11 — Version 1.0

**Goal:** Release the first complete version for Android.

### Scope

1. Fix what beta testers find.
2. Finish polish and accessibility: loading, error and empty states, large text, wide screens.
3. Complete the user documentation and release notes.

### Completion requirements

- [ ] The definition of version 1.0 in `PRODUCT_VISION.md` is met.
- [ ] The M8 targets still hold for the release build.
- [ ] No known problem loses data or performs an action nobody asked for.

**Depends on:** M10.

---

## M12 to M15 — After Version 1.0

Scope and requirements are written when a milestone starts. Their order may change.

- **M12 — Attachments and Voice:** attachments in chat; voice input, output and commands.
- **M13 — Search by Meaning:** needs a study of models that run on a phone beside Gemma.
- **M14 — Cloud Sync, Accounts and Encrypted Backup:** always optional. No provider is selected.
- **M15 — More Platforms:** the model currently runs through Android only.

---

# 5. Development Workflow — Required for Every Milestone

LatentSpace development must follow a repeatable workflow.

OpenCode must use the installed Superpowers skills where appropriate. Do not skip planning or testing just because a task appears small.

## Stage 1 — Understand

1. Read this roadmap.
2. Inspect the current Git branch and working tree.
3. Read relevant architecture and feature documentation.
4. Inspect the actual implementation.
5. Identify existing behavior that must be preserved.
6. Identify dependencies and risks.

Do not begin implementation before understanding the existing system.

## Stage 2 — Investigate and Plan

1. Use the appropriate Superpowers brainstorming and planning workflow.
2. Identify the smallest useful implementation scope.
3. Break the work into reviewable tasks.
4. Define acceptance requirements.
5. Identify required tests.
6. Record important architectural decisions.

For major architectural work, present the investigation and proposed design for review before implementation.

## Stage 3 — Implement

1. Create or use a dedicated task branch.
2. Follow the approved plan.
3. Use test-driven development where suitable.
4. Keep changes focused.
5. Avoid unrelated refactoring.
6. Update tests and documentation as part of the work.

## Stage 4 — Verify

1. Run relevant tests.
2. Run the full test suite when appropriate.
3. Run static analysis.
4. Build supported targets where possible.
5. Inspect the final diff.
6. Check for regressions and missing documentation.
7. Report anything that could not be verified.

Never claim a test or build passed unless it was actually run.

## Stage 5 — Review and Merge

1. Present a complete implementation report.
2. Include changed files and important decisions.
3. Include test and build results.
4. Include known limitations.
5. Wait for user review.
6. Commit and push only when authorized.
7. Open a pull request when appropriate.
8. Wait for merge confirmation.

A milestone is not complete merely because its code has been implemented or pushed.

## Stage 6 — Update the Roadmap

After each meaningful task:

1. Update the milestone status.
2. Mark only verified tasks as complete.
3. Record decisions and blockers.
4. Record test results and merge references.
5. Update the next recommended task.
6. Keep the roadmap aligned with the actual repository.

---

# 6. Task Tracking Rules

Each milestone should have its own task breakdown.

For every task, record:

- Task ID.
- Description.
- Status.
- Dependencies.
- Acceptance requirements.
- Test requirements.
- Related branch or pull request.
- Completion notes.

Do not mark a task complete until its acceptance requirements have been verified.

Do not mark a milestone complete until all required tasks are complete and the work has been merged.

If the scope changes, record why and update the milestone plan.

---

# 7. Architecture Decision Record

Important architecture decisions must be recorded separately when they affect multiple capabilities.

Recommended location:

`docs/architecture/decisions/`

Each decision should include:

- Problem.
- Context.
- Options considered.
- Chosen approach.
- Reason for the decision.
- Consequences.
- Date and status.

Do not rely on conversation history as the only record of an architectural decision.

---

# 8. Current Priority and Next Action

The current milestone is **M8 (Reliable Assistant)**: improve requests that change existing
items, then repeat the device evaluation. Direct chat is the default since 2026-12-29.

Follow the milestones in order. Work from M9 and M10 that does not depend on the assistant,
such as backup, export and trash, may start earlier.

Known limitation from M7: pending journal entries left by a crashed task are shown but not
recovered automatically or explicitly.

---

# 9. Definition of Project Completion

The first complete product is version 1.0, reached with M11 and defined in
[`PRODUCT_VISION.md`](../PRODUCT_VISION.md). The full vision also includes M12 to M15.

LatentSpace can be considered to have reached its initial complete vision when:

- The application has a stable identity and reliable local data storage.
- One general agent can work across different domain capabilities.
- The application controls permissions and tool execution.
- Notes and personal knowledge work reliably.
- Scheduling, reminders, and to-dos work reliably.
- Internet research includes source tracking and safe external access.
- Personal finance records and calculations are reliable.
- Shared memory connects relevant information across capabilities.
- The complete system is tested, documented, and usable.
- Supported platform builds and known limitations are clearly documented.

This does not mean development stops forever. It means the initial core vision has been delivered and future work can continue as new versions and improvements.

---

## Revision History

Roadmap history is preserved. Add new entries at the top; do not rewrite earlier ones.

| Date | Change |
|---|---|
| 2026-12-29 | Version 1.0 defined by the project owner as Android only and offline. Added M8 to M11 (reliable assistant, alpha, beta, version 1.0) and deferred M12 to M15 (attachments and voice, search by meaning, cloud, more platforms). Replaced the outdated "Current Priority" text, which still named M3 as next. |
| 2026-12-25 | M7-T5 Release Readiness and M7 closeout complete: `flutter pub get` resolved dependencies; `flutter analyze` 0 issues; `flutter test --reporter=compact` 2,215/2,215 passed; `flutter build apk --debug` produced and `apkanalyzer` verified `com.latentspace.app` version `1.2.0` code `19`. No Android device or emulator was available, so live-device launch and hardware interaction remain explicitly unverified. README and roadmap release status updated; M7 is Complete. |
| 2026-12-25 | Unified natural-language request routing (Project-Owner-approved) complete: PR #123 merged as `cdd1541` (implementation commit `6af5038`; deterministic `AssistantRequestRouter`, `ChatController` single-input routing through existing `AgentCoordinator`/`AgentRunner`/`ToolExecutor`/`ToolPermissionPolicy` with `enableFilesystem: false`, bounded prior `conversationContext` in `AgentPromptBuilder`, clarification-preserving chat fallback, `C4_UNIFIED_ASSISTANT.md` update; 6 new tests; 2,215 tests pass; `flutter analyze` 0 issues; Architecture, Security & Permissions, and QA reviews APPROVE; `CHANGELOG.md` updated as `1.3.0-dev.44`). M7 remains In Progress; M7-T5 is next. |
| 2026-12-25 | M7-T4 complete: PR #121 merged as `2df2f0f` (implementation commit `f7b8332`; `TaskRecoveryAssessment.hasUncertainActions` with `RecoveryCard` uncertain-outcome warning, per-task failure isolation in `RecoveryService.recoverInterruptedTasks`, `DatabaseBackupService` with `databaseClosed` guard, double integrity check, WAL/SHM sidecar handling and rollback, plus crash-recovery, backup/restore, and genuine SQLite v1 → v9 migration tests; 6 new tests; 2,209 tests pass; `flutter analyze` 0 issues; Architecture, Security & Data-Safety, and QA reviews APPROVE; `CHANGELOG.md` updated as `1.3.0-dev.43`). M7 remains In Progress; M7-T5 is next. |
| 2026-12-25 | M7-T3 complete: PR #119 merged as `72de57b` (implementation commit `6ed8ae1`; full production `toolRegistryProvider` permission/metadata audit + focused cross-capability integration tests; zero production defects found; 8 new tests; 2,203 tests pass; `flutter analyze` 0 issues; Architecture, Security, and QA reviews APPROVE; `CHANGELOG.md` updated as `1.3.0-dev.42`). M7 remains In Progress; M7-T4 is next. |
| 2026-12-24 | M7-T2 complete: PR #117 merged as `a377cde` (implementation commit `93557fd`; local-model `InferenceFailureKind` classification with safe messages, optional `generationTimeout` with scoped cancellation on `AgentRunner`, post-`await` cancellation and integrity-aware retrieval fallback in `ChatController`, and `conversation_manager.dart:287` fix bringing `flutter analyze` to 0 issues; 11 new tests; 2,195 tests pass; Architecture, Security, and QA reviews APPROVE; `CHANGELOG.md` updated as `1.3.0-dev.41`). Also backfilled `CHANGELOG.md` entries for standalone refactors PR #115 (`c4f3ca9`, `1.3.0-dev.39`, `CancellationManager`) and PR #116 (`828b507`, `1.3.0-dev.40`, `ConversationSubscriptionManager`). M7 remains In Progress; M7-T3 is next. |
| 2026-12-24 | M6-T5 complete & M6 Complete: PR #113 merged as `9d3a6a9` (implementation commit `41370d3`; explicit `globalOnly` SQL filter in `MemoryItemDao`/`MemoryQuery`/`MemoryService`, `MemoryRetriever` with exact framing budget and closing delimiter, single-pass untrusted-context integration into Chat and Agent; 9 new tests; 2,172 tests pass; one pre-existing analyzer info remains; Architecture, Security, and QA reviews APPROVE; `CHANGELOG.md` updated as `1.3.0-dev.38`). All M6 tasks (M6-T1 through M6-T5) are merged and verified on `main`. |
| 2026-12-24 | M6-T4 complete: PR #111 merged as `fd4f537` (implementation commit `f511b44`; Shared Memory UI under `lib/features/memory/` reachable from `LibraryPage`, over `MemoryService` with search, category filter, sensitivity/source/date display, edit, confirmed soft-delete, and safe errors; 5 new widget tests; 2,163 tests pass; one pre-existing analyzer info remains; `CHANGELOG.md` updated as `1.3.0-dev.37`). M6 remains In Progress; M6-T5 is next. |
| 2026-12-24 | M6-T3 complete: PR #109 merged as `ccbe209` (implementation commit `c5b1bca`; five shared-memory agent tools over `MemoryService` wired into `toolRegistryProvider` with normalized workspace isolation, sensitivity pre-checks, paginated conflict and global-scope lookups, cooperative cancellation, and content-free errors; 11 new tests; 2,158 tests pass; one pre-existing analyzer info remains; Architecture and Security reviews APPROVE; `CHANGELOG.md` updated as `1.3.0-dev.36`). M6 remains In Progress; M6-T4 is next. |
| 2026-12-22 | M3-T3 complete: PR #82 merged as `b4af82f` (implementation commits `ac1e155`, `0a614ef`, changelog commit `f71c95b`; scheduling agent tools - 14 tools over `SchedulingService`, 4 bounded safe reads and 10 permissioned destructive writes for events, reminders and todos, registered in `toolRegistryProvider`, with the IANA time-zone database loaded on first use; no schema change, no new dependency). M3 remains In Progress; the planner UI and local notifications are next. 1341 tests passed; one pre-existing analyzer info remains. |
| 2026-12-22 | M3-T2b complete: PR #78 merged as `842465b` (implementation commit `428da5b`, changelog commit `9e64a29`; scheduling domain service `SchedulingService` with validation, UTC storage, soft delete/restore and the parent-reminder lifecycle, plus the bounded upcoming-agenda aggregation `UpcomingItem`/`getUpcoming`; no schema change, no new dependency, no UI, tool or notification changes). M3 remains In Progress; the scheduling agent tools are next. 1283 tests passed; one pre-existing analyzer info remains. |
| 2026-12-22 | M3-T2a complete: PR #76 merged as `9300566` (implementation commit `9d7f4d8`, changelog commit `30699d8`; scheduling time engine `SchedulingTime` and bounded recurrence expansion `RecurrenceRule`/`expandOccurrences` with DST-correct wall-clock math, a strict iCalendar subset, a result limit and a hard iteration cap; `timezone ^0.11.2` added; no database, UI, tool or notification changes). M3 remains In Progress; the scheduling domain service is next. 1185 tests passed; one pre-existing analyzer info remains. |
| 2026-12-22 | M3-T1 complete: PR #74 merged as `9d6b4f5` (implementation commit `e3fc8fa`, changelog commit `eb434b1`; scheduling data foundation - `schedule_events`, `todo_items`, `reminders` tables, v6 → v7 migration preserving user data, three typed DAOs, UTC epoch millisecond converter, scheduling indexes; schema version 7; no new dependency). M3 is In Progress; the scheduling domain service is next. 1137 tests passed; one pre-existing analyzer info remains. |
| 2026-12-22 | M2-T5 complete: PR #72 merged as `8a21edd` (implementation commit `b02c99f`; Library UI for Notes with list, search, create, edit, confirmed soft delete, loading and safe error states, Riverpod providers and a refreshing controller, display helpers, and 27 library tests; no schema change, no new dependency, no agent/tool/chat changes). M2 is Complete; M3 is next. 1070 tests passed; one pre-existing analyzer info remains. |
| 2026-12-22 | M7-T1 T15 complete: PR #70 merged as `1f960ff` (implementation commits `3111235`, `bfc5858`; explicit recovery of preserved journal entries through an atomic claim over exact status and attempt count, a shared verified entry-processing path, and a confirmed History recovery action reporting only verified counters; no schema change). M7-T1 is complete; M2-T5 is next. 1043 tests passed; one pre-existing analyzer info remains. |
| 2026-12-22 | M7-T1 T14 complete: PR #69 merged as `e02b1f7` (implementation commit `bc10c7b`; successful-task cleanup generalized to every journal domain, including Notes, so completed tasks no longer leave blocking pending entries; `TaskCloseout` replaces `FilesystemTaskCloseout`). 1022 tests passed; one pre-existing analyzer info remains. |
| 2026-12-21 | M7-T1 T13 complete: PR #67 merged as `f17ad25` (implementation commit `1f23c08`; read-only task recovery assessment with journal status counts, allowlisted safe failure messages, a History task-detail recovery card, pinned snapshot-root validation, and best-effort path checks with documented race limits; no automatic recovery, reversal, retry, dismissal, or cleanup; no schema change). M7-T1 remains In Progress; explicit recovery of preserved journal entries is next. 1020 tests passed; one pre-existing analyzer info remains. |
| 2026-12-20 | M7-T1 T12 complete: PR #65 merged as `6d3a201` (implementation commit `2bd2272`; cancellation reporting in the Chat activity card and the surviving cancelled assistant message, strict safe-reason allowlisting over durable reversal reports, resolved-report filtering, and honest cleanup status reporting with no claim when the result is unknown; no schema change and no T1–T11 contract change). M7-T1 remains In Progress; T13 recovery is next. 942 tests passed; one pre-existing analyzer info remains. An earlier intermittent unrelated filesystem test failure passed 27/27 in isolation and did not recur on the full rerun. |
| 2026-12-20 | M7-T1 T11 complete: PR #63 merged as `e736e3a` (implementation commit `ed61345`; cancellation cleanup integration with workspace-backed provider composition for the Notes and filesystem reversal handlers, the journal reversal service, and the cleanup service; cleanup invoked once after a cancelled agent run with the outcome attached to `AgentRunResult`; cleanup failures contained; `ChatController` skips finalization only for a `cleaned` result and the assistant-message lifecycle ordering was corrected). M7-T1 remains In Progress; T12 is next and T13 remains pending. 891 tests passed; one pre-existing analyzer info remains. |
| 2026-12-20 | M7-T1 T10 complete: PR #61 merged as `eb863c4` (implementation commit `b566dc4`; cancelled interaction cleanup service with message ownership validation, per-snapshot ownership proof from journal manifests, verified snapshot deletion, skipped-reversal preservation, and one transactional removal of messages, snapshot rows, and task). M7-T1 remains In Progress; T11 and the remaining recovery and reporting work are pending. 865 tests passed; one pre-existing analyzer info remains. |
| 2026-12-20 | M7-T1 T9 complete: PR #59 merged as `28553fc` (implementation commit `423d677`; filesystem reversal handler with mandatory pre-mutation journaling, prior/expected manifests, ownership and state checks, protection against overwriting newer user changes, safe snapshot restoration, successful-task closeout, and preservation of failed or reversing entries for recovery). M7-T1 remains In Progress; T10 and the remaining work are pending. 825 tests passed; one pre-existing analyzer info remains. |
| 2026-12-19 | M7-T1 T7 correction complete: PR #57 merged as `9b4ff93` (implementation commit `0805afd`; failed reversal entries are preserved for recovery instead of deleted, their prior/expected state JSON remains available, unresolved failed entries block task deletion, and repeated passes neither retry them nor create duplicate reports; skipped entries keep their existing resolution behavior). T7 is complete including this correction; T9 and T13 recovery remain pending. 740 tests passed; one pre-existing analyzer info remains. |
| 2026-12-19 | M7-T1 T8 complete: PR #55 merged as `5ef7924` (implementation commit `88da741`; Notes reversal handler with `NoteState`, transactional create/update/delete reversal, exact prior-state restoration, newer-change protection, journal validation, and integration tests). M7-T1 remains In Progress; T9 and the remaining work are pending. 738 tests passed; one pre-existing analyzer info remains. |
| 2026-12-19 | M7-T1 T7 complete: PR #53 merged as `de23408` (implementation commit `bb17dcf`; journal reversal service with atomic claiming, newest-first processing, handler registry, durable failure reports, no automatic retry of reversing entries, and safe report limits). M7-T1 remains In Progress; T8 and the remaining work are pending. 694 tests passed; one pre-existing analyzer info remains. |
| 2026-12-18 | M7-T1 T6 complete: PR #51 merged as `38066e2` (implementation commit `d222b89`; tool reversibility contract with a required `AgentTool` declaration, explicit classifications for all 11 production tools, and `ReversalHandler`/`ReversalService` contracts). M7-T1 remains In Progress; T7 and the remaining work are pending. 657 tests passed; one pre-existing analyzer info remains. |
| 2026-12-18 | M7-T1 T5 complete: PR #49 merged as `b2bdcfe` (implementation commit `7075f60`; atomic Notes journaling with post-write verification and same-transaction journal entries). M7-T1 remains In Progress; T6 and the remaining work are pending. 649 tests passed; one pre-existing analyzer info remains. |
| 2026-12-18 | M7-T1 T4 complete: PR #47 merged as `91f7cf4` (implementation commit `5ea45d7`; database schema v6 with domain action journal, reversal failure reports, task-message links, and file snapshot expected state). M7-T1 remains In Progress; T5 and the remaining work are pending. 636 tests passed; one pre-existing analyzer info remains. |
| 2026-12-18 | M7-T1 T3 complete: PR #45 merged as `d35af41` (implementation commit `4ff6fd9`; truthful non-interruptible tool outcomes, cancellation observation metadata, permission cancellation race fix, and deterministic regression tests). M7-T1 remains In Progress; the remaining reversal, cleanup, recovery, and reporting work is pending. 605 tests passed; one pre-existing analyzer info remains. |
| 2026-12-18 | M7-T1 T2 complete: PR #43 merged as `ac02c1e` (implementation commit `643377b`; cooperative tool cancellation, executor guard, runner cancellation classification, and filesystem/Notes safe-point checks). M7-T1 remains In Progress; T3 and the remaining reversal, cleanup, recovery, and reporting work are pending. 600 tests passed; one pre-existing analyzer info remains. |
| 2026-12-18 | M7-T1 T1 complete: PR #41 merged as `bc32c66` (implementation commit `bb52ece`; per-task `ToolCancellation` with separate cancellation/disposal signals, `ToolContext` integration, and task-ID-guarded stale cancellation). M7-T1 remains In Progress; T2 and the remaining reversal, cleanup, recovery, and reporting work are pending. 589 tests passed; one pre-existing analyzer info remains. |
| 2026-12-18 | M2-T4b complete: PR #39 merged as `3ad5330` (implementation commit `26426b9`; destructive Notes tools). M2 In Progress; the next M2 task is M2-T5. M7-T1 (AgentRunner cancellation reliability) recorded and scheduled early, before M2-T5, as a Project Lead priority. |
| 2026-12-17 | M2-T4a complete: PR #37 merged as `5350982` (implementation commit `da90284`; Notes providers, safe read tools, registry integration, bounded outputs, untrusted-note notices, activity labels, and tests). M2 In Progress; next is M2-T4b (destructive Notes tools). |
| 2026-12-17 | M2-T3 complete: PR #35 merged as `1bb3697` (Notes domain service and tests). M2 In Progress; next is M2-T4. |
| 2026-12-17 | M2-T1 and M2-T2 complete: PR #32 merged as `02ec1e4` (Notes database schema) and PR #33 merged as `bcb9b63` (Notes DAO). M2 In Progress; next is M2-T3 (Notes domain service). |
| 2026-12-17 | M1 complete: M1-T6 (architecture documentation) merged as PR #30 (merge commit `76c8d3b`; documentation commit `3e2b40a`; documentation-only change, no Flutter tests run; `git diff --check` clean). M1 marked Complete; next is M2 (Notes and Personal Knowledge), not started. |
| 2026-12-17 | M1-T6a complete: PR #28 merged as `fba3227` (implementation commits `ec81791` and `17f26f9`; 467 tests passed; one pre-existing analyzer info issue in `conversation_manager.dart:287`; `git diff --check` clean). M1 In Progress; next is M1-T6 (architecture documentation update after implementation). |
| 2026-12-16 | M1-T5 complete: PR #26 merged as `5b9951e` (implementation commit `5d2a4f2`; 457 tests passed; one pre-existing analyzer info issue in `conversation_manager.dart:287`; `git diff --check` clean). M1 In Progress; next is M1-T6 (architecture documentation update after implementation). |
| 2026-12-16 | M1-T4 complete: PR #24 merged as `bc4e248` (final implementation commit `dabab2b`; 415 tests passed; one pre-existing analyzer info issue in `conversation_manager.dart:287`; `git diff --check` clean). M1 In Progress; next is M1-T5 (permission and audit regression matrix). |
| 2026-12-16 | M1-T3 complete: PR #22 merged as `d226aef` (final implementation commit `5eebc7c`; 402 tests passed; one pre-existing analyzer info issue in `conversation_manager.dart:287`; `git diff --check` clean). M1 In Progress; next is M1-T4 (domain service injection seam). |
| 2026-12-15 | M1-T2 complete: PR #20 merged as `128cac5` (371 tests passed; one pre-existing analyzer info issue in `conversation_manager.dart:287`). M1 In Progress; next is M1-T3. |
| 2026-12-15 | M1-T1 complete: PR #18 merged as `a3cd25a`. M1 In Progress; next is M1-T2. |
| 2026-12-15 | M0 complete: PR #16 merged as `8b0d648`. Next priority is M1 (Not Started). |
| 2026-12-15 | M0 progress: architecture documentation reconciliation prepared on `docs/m0-architecture-reconciliation` (in review, not merged). M0 remains In Progress. |
| 2026-12-15 | Roadmap established at `docs/roadmap/PROJECT_MILESTONES.md`. Statuses verified against `origin/main` (`141a232`): M0 In Progress (identity rename merged, documentation reconciliation pending); M1–M7 Not Started. |

---

**Roadmap ownership:** This file is the main source of truth for milestone order and progress. Update it as the project changes. Do not replace it with a new roadmap without preserving its history and decisions.
