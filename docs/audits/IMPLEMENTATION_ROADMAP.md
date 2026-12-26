# LatentSpace Remediation Implementation Roadmap

## Execution Status — 2026-12-26

- Branch: `remediation/complete-roadmap`
- PR: #127
- Verified foundation: DATA-01 to DATA-04, REC-01 to REC-03, DB-01/02, SEC-01, SEC-02 classification, APP-01/02/08.
- Blocked: complete cross-domain mutation journaling and all RT-07 physical acceptance.
- Remaining: activity presentation, discovery/navigation execution, assistant routing follow-ups, memory management/performance, security/research hardening, UI completion, CI/docs, and model runtime physical acceptance.
- Never run: full Flutter test suite. Use only focused test files and names.

**Status:** Prepared for implementation approval
**Basis:** `FULL_PROJECT_AUDIT.md`, `REMEDIATION_BACKLOG.md`, and 72 task files
**Rule:** No implementation work begins until the user approves this roadmap.

## 1. Verification Summary

The original audit is substantially accurate. Independent source review confirmed the critical data-refresh, startup recovery, interrupted tool-call, plaintext audit, SHA-256 startup, HTTP cancellation, stale UI, and missing application-catalog findings.

The audit is not a completion certificate. It contains planning hypotheses that require verification. The 72 tasks are mostly valid, but the implementation backlog should apply the corrections below.

### Task disposition

- **Valid without scope correction:** 58 tasks.
- **Valid but require narrowed or expanded scope:** 14 tasks:
  AUDIT-01, AUDIT-03, AUDIT-05, APP-03, APP-04, AI-06, MEM-02,
  MEM-04, UI-04, UI-06, RT-06, RT-07, SEC-01, and PERF-01.
- The 14 task IDs are grouped into scope corrections; these are not additional
  tasks and do not create an inventory beyond the 72 task files.
- **Merge in implementation:** AUDIT-01/AUDIT-03/AUDIT-05 into one shared outcome/presentation mapper; APP-03/APP-04 into one catalog record contract.
- **Keep as separate review gates:** AI-06 may finish as an architecture finding; it should not create a second agent loop.
- **No task should be silently removed:** task IDs remain in the audit history even when implementation is batched or later marked conditional.

### Corrections applied to task files

- `DATA-02` excludes filesystem because no mounted UI freshness gap was confirmed for it.
- `DATA-05` depends on `DATA-01`–`DATA-03` and crash/recovery states, not an unrelated feature audit.
- `REC-02` reconciles started tool calls atomically.
- `APP-02/APP-08` cover static route types and parameterized route instances.
- `PERF-01` also covers agent prompt observations and bounded conversation reads.
- `SEC-01` covers arguments, `resultJson`, and memory/audit payloads.
- `RT-05` depends on `RT-04`.
- `QA-03` depends on `QA-02`.
- `UI-02` does not depend on activity presentation.
- `MEM-02` and `MEM-04` are Medium, investigation-led work.
- `UI-06` is Medium and conditional on product scope.
- `DB-02` is High.

## 2. Final Implementation Order

| Order | Phase | Tasks | Why here |
|---|---|---|---|
| 1 | Data refresh foundation | DATA-01, DATA-02, DATA-03, DATA-04 | Prevent stale user data and add external mutation propagation first. |
| 2 | Recovery and persistence integrity | REC-01, REC-02, REC-03, DB-01, DB-02 | Protect task and database truth before expanding execution behavior. |
| 3 | Audit and mutation security | SEC-01, SEC-02 | Redact audit payloads and journal reversible mutations before broader agent automation. |
| 4 | Activity transparency | AUDIT-01/02/03/05/06 | Present verified terminal states after recovery and audit contracts exist. |
| 5 | Application awareness | APP-01/02/03/04/05/06/07/08/09 | Register real routes/pages/current context before navigation tools consume them. |
| 6 | Routing and execution | AI-01/02/03/04/05/06/07, SEC-03, PERF-01, DATA-05, AUDIT-04 | Improve one existing orchestration path; finish verified outcomes, integration tests, and record links after their prerequisites exist. |
| 7 | Memory | MEM-01/02/03/04/05/06/07, PERF-02 | Add capture/retrieval/source control only after the existing domain and routing contracts are stable. |
| 8 | Research and domain capability hardening | RES-01, SEC-04, selected UI-04 findings | Fix security/runtime gaps; do not expand unrelated features. |
| 9 | UI/UX and feature completion | UI-01/02/03/04/05/06 | Apply verified polish after behavior and refresh contracts are stable. |
| 10 | CI and documentation | QA-01/02/03/04/05/06/07, DOC-01/02/03/04/05/06 | Protect the implemented result and align public status evidence. |
| 11 | Model runtime separate gate | RT-01/02/03/04/05/06/07 | Remain separate from unrelated work and tied to PR #126 review/merge status. |
| 12 | Release verification | RT-07 and final regression/physical acceptance | Only after automated gates and device reconnect. |

## 3. Dependency Graph

```text
DATA-01 -> DATA-02 -> DATA-03 -> DATA-04
DATA-01/02/03 -> DATA-04 (other feature audit)
DATA-01/02/03 + REC-01/02 -> DATA-05 -> UI-05

REC-01 -> REC-02 -> REC-03
REC-01/02 -> AUDIT-01/03/05/06

SEC-01 -> AUDIT-02
REC-03 -> SEC-02
AI-01/02 -> SEC-03 -> AI-07

APP-01 -> APP-02/03/04
APP-02/03/04 -> APP-05/06/07
APP-05/06/07 -> APP-08/09
APP-01/02/06 -> AUDIT-04

AI-01 -> AI-02/03/04/05/07
DATA-05 + APP-08/09 + SEC-03 -> AI-07

MEM-01 -> MEM-02/03/05/06/07
MEM-03 -> MEM-04/PERF-02

RT-01/02 -> RT-03 -> RT-04/05 -> RT-06 -> RT-07
QA-01 -> QA-02 -> QA-03/04/05 -> QA-06/07
```

## 4. Recommended First Task

Start with **DATA-01**: introduce the smallest shared post-commit domain-change notification abstraction.

Why first:
- It removes a confirmed stale-state root cause.
- It is independent of PR #126 and model runtime.
- It supplies the integration seam required for Library, Planner, Finance, and Memory tests.
- It has no database migration requirement.

The first implementation batch should contain:
1. DATA-01
2. DATA-02
3. DATA-03
4. DATA-05 only after REC-01/02 are complete

Do not begin DATA-04 or DATA-05 until their prerequisites are complete.

## 5. Implementation Batch Details

### Batch 1 — Reliable domain updates

**Tasks:** DATA-01, DATA-02, DATA-03

**Required tests:**
- Agent write followed by mounted Library, Planner, Finance, and Memory provider update.
- Commit success publishes once.
- Commit failure publishes no success event.
- Duplicate/subsequent mutations do not leave stale filters or selected months.
- Restart and navigation-away/back persistence tests.

**Exit criteria:**
- Agent mutations update mounted UI without reopen or manual refresh.
- No provider refresh occurs before persistence commit.
- Each domain mutation has deterministic provider coverage.

### Batch 2 — Task recovery integrity

**Tasks:** REC-01, REC-02, REC-03, DB-01, DB-02

**Required tests:**
- Startup recovery success, partial failure, and repeated recovery.
- Crash during tool start/execution/settlement.
- Outstanding tool calls become interrupted/uncertain, never running forever.
- Pending journal entries have explicit resolved/deferred/unknown behavior.
- Backup verification includes `integrity_check` and `foreign_key_check`.
- Status values reject unknown values at repository boundaries.

**Exit criteria:**
- No active task silently remains and blocks every later task.
- No tool call falsely remains running after restart.
- No pending mutation is reported as successful without verified state.

### Batch 3 — Security and audit payload

**Tasks:** SEC-01, SEC-02

**Required tests:**
- Raw arguments and `resultJson` do not expose secrets or personal text.
- Memory/audit event payload redaction.
- Understanding scope mismatch denies tool execution.
- Scope cache and restart behavior remain permission-safe.
- Reversible/irreversible domain mutations use explicit contracts.

**Exit criteria:**
- Existing permission system remains authoritative.
- The model cannot grant its own permissions or widen tool scope.
- Reversible mutations preserve a journal or are explicitly classified irreversible.

### Batch 4 — Agent activity

**Tasks:** AUDIT-01, AUDIT-02, AUDIT-03, AUDIT-05, AUDIT-06

**Implementation merge:**
- Use one outcome-presentation mapper for `AUDIT-01/AUDIT-03/AUDIT-05`.
- Tool input/result summaries remain separate allowlisted adapters.

**Required tests:**
- Task start, tool start/finish, success, failure, cancellation, interruption.
- Safe input summary, safe result summary, no raw prompts/secrets.
- Verified record links to existing pages.
- History survives restart.

**Exit criteria:**
- No unknown or uncertain outcome renders as success.
- Users can open verified affected records.

### Batch 5 — Application awareness

**Tasks:** APP-01–APP-09

**Implementation merge:**
- Merge APP-03/APP-04 into one catalog element record.
- APP-02/APP-08 must cover static route types and parameterized instances.

**Required tests:**
- Primary and pushed routes.
- Note/task detail route parameters.
- Unknown route and stale route instance.
- Current page on tab and pushed-page transitions.
- Discovery/navigation permission and cancellation.

**Exit criteria:**
- The agent has a maintained catalog, not a handwritten prompt-only route list.
- Navigation accepts only registered IDs/route instances.

### Batch 6 — Routing and verified execution

**Tasks:** AI-01/02/03/04/05/06/07, SEC-03, PERF-01, DATA-05, AUDIT-04

**Required tests:**
- English, Tagalog, Taglish, conceptual, personal-data, action, and follow-up requests.
- False-positive and ambiguous destructive requests.
- Tool success/failure/denial/cancellation/missing observation.
- Typed follow-up record/operation references.
- Ordinary chat and agent prompt context budgets.

**Exit criteria:**
- No action response claims success without a verified typed tool outcome.
- Ambiguous destructive requests ask before executing.
- No second agent loop or duplicate permission system is introduced.

### Batch 7 — Memory

**Tasks:** MEM-01/02/03/04/05/06/07, PERF-02

**Required tests:**
- Capture policy, duplicate/sensitive/transient cases.
- Lexical retrieval, sensitivity/workspace filtering, source links.
- Meaning retrieval remains a spike unless measurements justify implementation.
- Correct/delete/restart and soft-deleted memory exclusion.
- Query-count benchmark for tags/links.

**Exit criteria:**
- Memory capture is policy-controlled and user-visible.
- Retrieval is bounded and source references are verified.

### Batch 8 — Research and capability hardening

**Tasks:** RES-01, SEC-04

**Required tests:**
- DNS rebind, redirect, pinned-address mismatch, timeout, stream cancellation.
- Search snippets use untrusted-content delimiters and bounded source metadata.
- Live network tests remain separately classified.

**Exit criteria:**
- The HTTP destination cannot change from validated address to another address.
- Cancellation is prompt and resources are released.

### Batch 9 — UI/UX

**Tasks:** UI-01/02/03/04/05/06

**Required tests:**
- Narrow/wide layouts, large text, touch target bounds, semantics.
- Mounted-page refresh.
- Fixed error copy and retry.
- Conditional export/backup behavior or explicit no-feature status.

**Exit criteria:**
- UI copy matches existing behavior.
- No confirmed control below the 48 px minimum remains.
- Destructive operations retain confirmation.

### Batch 10 — CI and documentation

**Tasks:** QA-01/02/03/04/05/06/07, DOC-01/02/03/04/05/06

**Required gates:**
- Static analysis.
- Full unit/widget suite.
- Migration/database suite.
- Agent integration suite.
- Android debug APK.
- Required branch checks.

**Exit criteria:**
- PRs cannot merge on a failing required check.
- README, architecture, database, C4, and roadmap evidence agrees with source.

### Batch 11 — Model runtime separate from PR #126

**Tasks:** RT-01/02/03/04/05/06/07

**Requirements:**
- RT-01/02 may be fixed only with explicit approval and on a separate implementation change.
- RT-06 must contain separate sections for model runtime, reminders/reboot, SAF, and live research.
- RT-07 should record model acceptance and any independent runtime acceptance gaps separately.

**Exit criteria:**
- Download cancellation races response acquisition.
- Startup verifies size and SHA-256 before native load.
- Setup and background load states are truthful and recoverable.
- Physical acceptance passes or is documented as blocked.

## 6. Priorities

### P0 — Critical

DATA-01/02/03/05, REC-01/02, DB-02, SEC-01/02/03, AUDIT-01/03/05, APP-01/02/05/06/07, AI-01/02/03/04/07, RES-01, RT-01/02/04/05/07.

### P1 — High

DATA-04, REC-03, AUDIT-02/04/06, APP-03/04/08/09, AI-05, MEM-01/03/05/06/07, SEC-04, UI-02/03/05, QA-01/02/03/04/05/07, RT-03/06, DB-01.

### P2 — Medium or conditional

MEM-02/04, AI-06, UI-01/04/06, DOC-06, QA-06, PERF-02.

## 7. Required Tests and Physical Device Work

All implementation batches require their focused unit/widget/integration tests plus `flutter analyze`, `flutter test`, `git diff --check`, and an Android build where applicable.

Physical Android acceptance requires:
- Reconnected Realme 8 4G or equivalent API 33 device.
- Model download, resume, cancellation, corrupt-file, storage-full, and SHA-256 cases.
- Native load, inference, restart, lifecycle, memory pressure, and chat responsiveness.
- Reminder delivery and reboot rescheduling.
- SAF import, cancellation, interrupted copy, and storage-full behavior.
- Live DuckDuckGo markup/rate-limit/network-failure behavior.
- IndexedStack stale-state and crash recovery while active tool execution.

Until device access exists, mark only automated verification complete.

## 8. Risks and Blockers

- PR #126 remains open and must not be merged or modified without explicit authorization.
- The Realme device is disconnected.
- Live model download is 2.5 GB; storage/network and memory evidence are not complete.
- Shared data-change notifications must publish after commit and not before.
- Recovery semantics must never claim uncertain success.
- Agent action scope and tool outcomes need typed enforcement.
- App-awareness catalog maintenance may drift unless route/control registration is covered by tests.
- Memory semantic retrieval should remain a measured spike until relevance/cost evidence exists.
- Research DNS pinning can require platform-specific implementation and cannot be treated as source-only complete.
- Backup/export UI is conditional until product scope is confirmed.

## 9. Definition of Done for Every Phase

A phase is complete only when:
- All required code is limited to its task scope.
- Focused tests fail before and pass after where behavior is new/fixed.
- Relevant full-suite/analyzer/build checks are run and reported truthfully.
- Permissions, cancellation, recovery, privacy, and data integrity retain existing behavior.
- The independent code review has no unresolved critical or high finding.
- Documentation is updated where behavior/status changed.
- Physical requirements are either passed or explicitly blocked.
- The phase PR is approved before merge.

## 10. Missing or Split Work

The 72-task audit is mostly complete, but implementation should add or fold the following:
- Dynamic route templates and route-instance validation: APP-02/APP-08.
- Bounded ordinary chat plus tool-observation prompt budgets: PERF-01.
- Audit `resultJson` and memory/audit payload redaction: SEC-01.
- Typed understanding scope: SEC-03.
- Verified result enforcement matrix: AI-07.
- Independent live reminder/reboot, SAF, and live research checks: RT-06/RT-07 subgroups.
- Conditional normal-user export/backup decision: UI-06.

No official roadmap milestone ID is invented or marked complete by this document.
