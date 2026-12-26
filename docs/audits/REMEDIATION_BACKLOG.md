# LatentSpace Remediation Backlog

## Execution Status — 2026-12-26

Active implementation branch: `remediation/complete-roadmap`

Verified implemented and in PR #127:
- DATA-01, DATA-02, DATA-03, DATA-04
- REC-01, REC-02, REC-03
- DB-01, DB-02
- SEC-01
- SEC-02: cross-domain mutations now carry explicit irreversible classifications; Notes remains the verified reversible journal-backed domain
- APP-01, APP-02, APP-08: central catalog, registered route IDs, and parameter requirements

Verified focused regressions:
- Mounted Library, Planner, Finance, and Memory provider refresh
- Recovery startup, interrupted tool-call reconciliation, and backup/status integrity
- Memory capture, retrieval, lifecycle, chat reliability, unified routing
- Tool reversibility, Finance write behavior, Scheduling tools, model setup, and agent activity widgets

Blocked:
- SEC-02: complete cross-domain mutation journaling remains an implementation task for Finance, Scheduling, and Memory. The explicit irreversible policy is now in place and accepted until verified reversals exist.
- RT-07 and physical acceptance: device/network/model evidence unavailable.

PR boundary:
- PR #126 remains separate and is not to be merged or closed.
- PR #127 contains only the remediation foundation branch work.

**Status:** Planning only
**Authority:** This Markdown backlog is authoritative until a GitHub project or issue system is adopted.
**Audit:** `docs/audits/FULL_PROJECT_AUDIT.md`
**PR boundary:** PR #126 remains separate and is not included in this backlog as merged baseline work.

## Task Rules

Each task has a dedicated file under `docs/audits/remediation-tasks/`. Tasks do not modify roadmap milestone IDs or database behavior merely to satisfy an audit. A task is complete only after code review and its listed tests pass.

## Phase 1 — Critical Data Flow and Agent Reliability

**Objective:** Ensure every domain mutation becomes visible and every interrupted task has an honest recoverable state.

**Tasks:** DATA-01, DATA-02, DATA-03, DATA-04, DATA-05, REC-01, REC-02, REC-03

**Entry:** Existing domain services and providers are understood.

**Dependencies:** None, except DATA-03 depends on DATA-01/02.

**Outcome:** External agent mutations refresh UI; startup and crash recovery are explicit and verified.

**Exit:** Agent-write-to-mounted-screen tests pass for Notes, Planner, Finance, and Memory; crash/pending-state tests pass.

## Phase 2 — Agent Activity and Transparency

**Objective:** Provide useful, safe, persistent activity details and verified outcomes.

**Tasks:** AUDIT-01, AUDIT-02, AUDIT-03, AUDIT-04, AUDIT-05, AUDIT-06

**Dependencies:** REC-01/02 may supply final activity states.

**Outcome:** Users can understand tool execution, failure, cancellation, and affected records without raw secrets or reasoning.

**Exit:** Task history/detail tests cover success, failure, cancellation, interrupted calls, and record links.

## Phase 3 — Application Awareness

**Objective:** Give the assistant a maintained view of routes, controls, current page, and navigation.

**Tasks:** APP-01, APP-02, APP-03, APP-04, APP-05, APP-06, APP-07, APP-08, APP-09

**Entry:** The main shell and route/push flows are stable.

**Dependencies:** Data navigation links may reuse APP-04/06; no model setup implementation.

**Outcome:** A catalog-backed, testable application map supports discovery and approved navigation.

**Exit:** Catalog coverage tests pass and navigation tools preserve permission boundaries.

## Phase 4 — Assistant Understanding and Execution

**Objective:** Improve routing, context, and verified action responses.

**Tasks:** AI-01, AI-02, AI-03, AI-04, AI-05, AI-06, AI-07

**Dependencies:** DATA-01 and APP-01 establish data/navigation integration; model state is separate.

**Outcome:** The existing orchestration remains shared, routing is more reliable, and only verified tool results are reported.

**Exit:** Routing, follow-up, English/Tagalog/Taglish, and verified-outcome tests pass.

## Phase 5 — Shared Memory

**Objective:** Make memory capture, retrieval, source links, and management reliable.

**Tasks:** MEM-01, MEM-02, MEM-03, MEM-04, MEM-05, MEM-06, MEM-07

**Dependencies:** DATA-01/03 for UI refresh and AI-04 for context integration.

**Outcome:** Users retain control and the assistant retrieves bounded relevant memories tied to sources where possible.

**Exit:** Capture/retrieval/update/delete/source tests pass; performance work is measured.

## Phase 6 — UI/UX and Feature Completion

**Objective:** Remove stale, misleading, inaccessible, or incomplete user experiences.

**Tasks:** UI-01, UI-02, UI-03, UI-04, UI-05, UI-06

**Dependencies:** DATA-01/03 and AUDIT-05/06.

**Outcome:** UI refresh, copy, retry, touch targets, and end-to-end flows are consistent.

**Exit:** Widget tests include small/large text, narrow/wide layouts, stale-state, retry, and error states.

## Phase 7 — Security, Performance, and Reliability

**Objective:** Reduce data exposure, clarify recovery, preserve permissions, and remove measured bottlenecks.

**Tasks:** SEC-01, SEC-02, SEC-03, SEC-04, RES-01, PERF-01, PERF-02, DB-01, DB-02

**Dependencies:** REC-01/02, MEM-03, RT-01/02/03.

**Outcome:** Sensitive audit data is controlled, pending mutations are explicit, and database/retrieval work is measured.

**Exit:** Security audit, database backup/FK, retrieval, context, and bounded concurrency tests pass.

## Phase 8 — Documentation and CI

**Objective:** Align implementation evidence and automate quality checks.

**Tasks:** DOC-01, DOC-02, DOC-03, DOC-04, DOC-05, DOC-06, QA-01, QA-02, QA-03, QA-04, QA-05, QA-06, QA-07

**Dependencies:** Phase findings should be settled before status docs claim completion.

**Outcome:** Docs describe source truth and CI protects every PR.

**Exit:** No known stale statements in required docs and required CI checks protect PRs.

## Phase 9 — Model Runtime and Release Verification

**Objective:** Complete model setup/runtime remediation and physical release verification.

**Tasks:** RT-01, RT-02, RT-03, RT-04, RT-05, RT-06, RT-07

**Dependencies:** RT-01/02/03 precede physical acceptance; RT-06 defines procedures for RT-07.

**Outcome:** Downloads stop safely, startup verifies integrity, recovery is truthful, and release procedures are reproducible.

**Exit:** Automated tests pass and physical checks are recorded as pass/fail/blocked; PR #126 is still separately reviewed.

## Master Task Index

| ID | Title | Priority | Phase |
|---|---|---|---|
| DATA-01 | Shared data-change notification system | Critical | 1 |
| DATA-02 | Connect domain services to notifications | Critical | 1 |
| DATA-03 | Connect feature providers | Critical | 1 |
| DATA-04 | Audit remaining features | High | 1 |
| DATA-05 | Synchronization persistence tests | Critical | 1 |
| REC-01 | Surface startup recovery failures | Critical | 1 |
| REC-02 | Reconcile interrupted tool activity | Critical | 1 |
| REC-03 | Define pending journal outcomes | Critical | 7 |
| AUDIT-01 | Improve agent activity timeline | Critical | 2 |
| AUDIT-02 | Display safe tool input summaries | High | 2 |
| AUDIT-03 | Display tool result summaries | Critical | 2 |
| AUDIT-04 | Link activities to records | High | 2 |
| AUDIT-05 | Improve failure and cancellation reporting | Critical | 2 |
| AUDIT-06 | Verify activity survives restart | High | 2 |
| APP-01 | Central application-awareness system | Critical | 3 |
| APP-02 | Register application pages/routes | Critical | 3 |
| APP-03 | Register controls/dialogs | High | 3 |
| APP-04 | Describe elements and purposes | High | 3 |
| APP-05 | Create discovery tools | Critical | 3 |
| APP-06 | Create safe navigation tools | Critical | 3 |
| APP-07 | Provide current-page context | Critical | 3 |
| APP-08 | Validate catalog against routes | High | 3 |
| APP-09 | Test discovery/navigation | High | 3 |
| AI-01 | Audit complete routing | Critical | 4 |
| AI-02 | Improve request understanding | Critical | 4 |
| AI-03 | Improve personal-data access | Critical | 4 |
| AI-04 | Improve follow-up context | Critical | 4 |
| AI-05 | Test English/Tagalog/Taglish | High | 4 |
| AI-06 | Review orchestration consolidation | High | 4 |
| AI-07 | Require verified action responses | Critical | 4 |
| MEM-01 | Define memory capture rules | High | 5 |
| MEM-02 | Improve automatic memory capture | Medium | 5 |
| MEM-03 | Improve memory retrieval | High | 5 |
| MEM-04 | Investigate meaning-based retrieval | Medium | 5 |
| MEM-05 | Link memories to source records | High | 5 |
| MEM-06 | Improve memory management UI | High | 5 |
| MEM-07 | Verify memory update/delete | High | 5 |
| DOC-01 | Reconcile README | High | 8 |
| DOC-02 | Update database documentation | High | 8 |
| DOC-03 | Update application architecture | High | 8 |
| DOC-04 | Reconcile assistant documentation | High | 8 |
| DOC-05 | Reconcile roadmap evidence | High | 8 |
| DOC-06 | Add documentation alignment process | Medium | 8 |
| QA-01 | Add analysis CI | High | 8 |
| QA-02 | Add test CI | High | 8 |
| QA-03 | Add migration CI | High | 8 |
| QA-04 | Add agent integration CI | High | 8 |
| QA-05 | Add Android build CI | High | 8 |
| QA-06 | Improve CI failure reporting | Medium | 8 |
| QA-07 | Protect PRs with required checks | High | 8 |
| RT-01 | Fix download cancellation | Critical | 9 |
| RT-02 | Verify SHA-256 before loading | Critical | 9 |
| RT-03 | Audit download recovery/resume | High | 9 |
| RT-04 | Verify background loading | Critical | 9 |
| RT-05 | Verify first-run setup | Critical | 9 |
| RT-06 | Create physical testing procedure | High | 9 |
| RT-07 | Run physical Android acceptance | Critical | 9 |
| UI-01 | Fix stale and misleading UI copy | Medium | 6 |
| UI-02 | Fix provider error/retry states | High | 6 |
| UI-03 | Fix touch targets and accessibility | High | 6 |
| UI-04 | Review all normal-user controls | High | 6 |
| UI-05 | Add stale refresh/regression tests | High | 6 |
| SEC-01 | Redact or protect tool arguments | Critical | 7 |
| SEC-02 | Implement domain mutation journaling | Critical | 7 |
| SEC-03 | Machine-check understanding scope | Critical | 7 |
| SEC-04 | Wrap and retain untrusted search content safely | High | 7 |
| RES-01 | Rebind-safe research networking | Critical | 7 |
| PERF-01 | Bound ordinary Chat context | High | 7 |
| PERF-02 | Optimize memory retrieval hydration | Medium | 7 |
| DB-01 | Add foreign-key backup verification | High | 7 |
| DB-02 | Validate persisted status values | High | 7 |
| UI-06 | Confirm normal-user export and backup access | Medium | 6 |

## Dependency Map

- DATA-01 → DATA-02 → DATA-03
- REC-01/REC-02 + DATA-01/02/03 → DATA-05 → UI-05
- REC-01/REC-02 → AUDIT-05/AUDIT-06
- REC-03/SEC-02 → reversal and cancellation verification
- APP-01 → APP-02/03/04 → APP-05/06/07 → APP-08/09
- AI-01 → AI-02/03/04/05/06/07
- MEM-01 → MEM-02/03/04/05/06/07
- RT-01/02/03/04/05 → RT-06 → RT-07
- QA-01/02/03/04/05 → QA-06/07
- DOC-01/02/03/04/05 follow implementation evidence and not roadmap assumptions

## Critical Path

DATA-01/02/03 → REC-01/02 → DATA-05/AUDIT-01/03/05/06 → APP-01/05/06/07/08/09 → SEC-03/AI-01/02/03/04/07/AUDIT-04 → RT-01/02/03/04/05/06/07 → QA-07/DOC reconciliation → release.

## Parallel Execution

Safe after task boundaries are defined:
- DOC-01/02/03/04/05
- UI-01/02/03
- QA-01/02/05
- PERF-01/PERF-02
- MEM-04 research spike

Do not parallelize shared-file changes in DATA-01/02/03 or APP-01/05/06/07. Do not parallelize RT-01/02/03 with each other before the download interfaces are agreed.

## Five Highest-Priority Tasks

1. DATA-01/02/03 — agent mutations must update application state.
2. REC-01/02 — interrupted tasks and tool activity must be honest.
3. RT-01/02/04 — model download/load integrity and cancellation.
4. SEC-01/03/02 — protect sensitive data and permission scope.
5. AI-01/07 — routing and verified action outcomes.

## End-to-End Verification Scenarios

### Scenario 1 — Creating a Note
1. User asks the assistant to create a note.
2. The router selects the agent path.
3. Understanding and tool permissions are validated.
4. `create_note` calls `NotesService`.
5. The database persists the note.
6. Data-change notification refreshes Library.
7. Activity records the verified operation.
8. The assistant reports the result and the user can open the note.

### Scenario 2 — Creating a Reminder
1. User requests a reminder.
2. The assistant resolves date, time, and target.
3. `create_reminder` validates through `SchedulingService`.
4. Planner refreshes and the reminder notification is scheduled.
5. Activity records success or a defined failure.
6. The user can open the reminder.

### Scenario 3 — Application Awareness
1. User asks where a feature is.
2. Discovery searches the registered catalog.
3. The assistant reports the current location and purpose.
4. An approved navigation request opens only a registered route.
5. Current-page context is updated and visible activity is recorded.

### Scenario 4 — Failed Action
1. User requests an action.
2. Validation, permission, cancellation, or database failure occurs.
3. Task/tool/activity records the exact terminal state.
4. The assistant reports the failure honestly.
5. No false success or affected record link is shown.

### Scenario 5 — Conversation Follow-Up
1. User requests a mutation.
2. The operation is verified.
3. The user changes one detail.
4. The router resolves the existing verified record or asks for clarification.
5. Only the approved record is updated.
6. Activity and UI display the verified result.

### Scenario 6 — Application Restart
1. Agent creates or updates records.
2. Application closes or crashes.
3. Database reopens.
4. Pending/interrupted activity is reconciled honestly.
5. Records, provider state, and history remain available.
6. The agent can retrieve persisted personal data where permissions apply.

## Risk Register

| Risk | Mitigation |
|---|---|
| Breaking existing features | Preserve domain service/tool interfaces and run cross-capability tests. |
| Database migration failure | Use reversible migrations, backups, data-preservation tests, and migration CI. |
| Data loss | Never publish success before commit; verify pending journal state; add no-destructive recovery defaults. |
| Permission bypass | Route every tool through `ToolExecutor`/`AgentRunner`; test understanding scope and task caches. |
| Incorrect agent actions | Require verified tool outcomes and clarification for ambiguous targets. |
| Stale UI state | Use shared post-commit notifications or reactive streams and mounted-page tests. |
| Increased model context | Shared bounded context budgets and bounded retrieval output. |
| Performance degradation | Profile candidate hydration, startup, provider rebuilds, and native model loads before optimizing. |
| Android compatibility | Keep platform code API-aware and complete physical API 33 acceptance. |
| Duplicate architecture | Preserve existing coordinator/runner; add no second agent loop. |
| Incomplete tests | Gate tasks on focused unit/widget/integration tests and CI. |
| Incorrect documentation | Make source evidence and verification dates authoritative. |
| Parallel development conflicts | Use task ownership and no shared-file parallelism for DATA/APP/RT foundations. |
| Secret exposure | Redact persisted arguments and logs; prohibit raw exceptions in normal UI. |

## Backlog Quality Review

Before implementation, a reviewer should confirm:

1. All confirmed findings have one or more task IDs.
2. Every task has problem, context, root-cause status, intended behavior, solution, steps, dependencies, files, tests, acceptance, definition of done, and risks.
3. Shared root causes are resolved in DATA/REC/APP/AI foundations.
4. No task adds a second agent loop or bypasses permissions.
5. Database work includes migration, transaction, and rollback planning.
6. UI work preserves confirmation and permission steps.
7. Runtime-only issues are not reported as completed.
8. PR #126 remains separate and mergeable only by explicit authorization.
9. Roadmap milestone IDs are unchanged unless separately approved.
10. No task claims physical Android verification without device evidence.

## Final Backlog Report

- **Confirmed issues:** 28
- **Suspected issues:** 6
- **Runtime-only issues:** 8
- **Remediation tasks:** 72
- **Implementation phases:** 9
- **Critical dependencies:** DATA-01/02/03; REC-01/02/03; RT-01/02/03; APP-01/05/06/07; QA-07
- **Critical path:** data and crash foundations → activity transparency → app awareness → routing/action verification → model/runtime verification → CI/docs/release.
- **Parallel task groups:** documentation tasks, independent UI copy/accessibility work, independent CI setup, memory/performance research, and isolated test suites.
- **Physical Android tasks:** RT-06 and RT-07; RT-01/02/03/04/05 also require device verification where native behavior is involved.
- **Blockers requiring user input:** no implementation input is required for this planning-only backlog. Physical-device acceptance remains blocked until the Realme is connected and model/network setup is available.
