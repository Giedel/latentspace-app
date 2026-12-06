# LatentSpace — Project Handoff

> Working document for AI coding agents. It describes the **actual** current state.
> Always re-verify Git facts before acting: `git status -sb`, `git log --oneline -10`.

Last reviewed: **2026-12-07** (repository inspected by an agent; not committed before this handoff).

---

## A. Project Overview

**What LatentSpace is**

LatentSpace is a general-purpose, local-first AI agent platform built with Flutter. It runs entirely on-device and uses on-device inference (Google Gemma via LiteRT-LM) to interpret text, speech-to-text audio, and images, draft an AI review report, and mutate local data only after the user approves. Personal and financial administration (tasks, schedules, reminders, expenses) is an initial use case, not a product limitation.

**Main goals and design principles**

- Strictly offline-first and private: inference, data, and persistence stay on the device.
- The AI is an extractor/drafter, not an autonomous mutator: the user reviews and approves results before domain changes.
- Atomic, all-or-nothing commits for approved multi-record results (long-term target).
- Feature-based modular architecture with UI, Riverpod logic, repositories, and native runtime cleanly separated.
- Backend-independent contracts so storage/inference backends can be swapped later.
- Predictable resource use on mid-range Android hardware.

**Current architecture (implemented)**

- `lib/core/ai/runtime/` — `InferenceEngine` contract and `LiteRtEngine` over Android platform channels.
- Android Kotlin (`android/app/src/main/kotlin/com/example/latentspace/`) — inference and SAF model-import channels.
- `lib/core/database/` — Drift/SQLite schema (version 3), DAOs, repositories, Riverpod DI.
- `lib/core/filesystem/` — `SandboxFileSystem` contract, temporary-directory backend, path safety, snapshots.
- `lib/core/ai/agent/tools/` — tool contracts, schema-subset validator, registry, permission policy, executor, five filesystem tools.
- `lib/core/ai/agent/` — Phase C1 `AgentRunner`, prompt builder, response parser, models, status constants.
- `lib/core/services/` — `RecoveryService` skeleton and service DI.
- `lib/features/` — home screen and the temporary AI runtime test screen.

**Main technologies and environment**

- Flutter 3.50.1 (stable), Dart 3.14.0, `pubspec.yaml` version `1.2.0+19`.
- Primary target Android (Flutter default minSdk, currently 24; SDK 36 toolchain), Java 17.
- State management: `flutter_riverpod` ^3.5.0. UI: Material 3 via `material_ui` ^1.1.0.
- Persistence: `drift` 2.35.x with `sqlite3` 3.x native bindings, `path_provider`, `path`, `uuid`.
- Dev: `flutter_lints`, `drift_dev`, `build_runner`.

**Important technical decisions**

- Schema version 3, `foreign_keys = ON`, WAL journal, `synchronous = NORMAL`, `busy_timeout = 5000`.
- Tools use workspace-relative paths only via `SandboxFileSystem`; absolute paths and `..` are rejected.
- The temporary-directory backend is for development/tests; an Android SAF backend is not implemented.
- `ToolExecutor` always validates → authorizes → executes; tools do not construct storage.
- `AgentRunner` enforces a single active task and cooperative cancellation.
- A tool-call row must never be left with `approval_state = pending` after the call is completed or cancelled before execution.

---

## B. Current Development Status

**Current phase:** Phase C — Agent Loop, sub-phase **C1**, under review in PR #5.
Phase A and Phase B are complete and merged to `main` via PR #4.
**Later C sub-phases (C2+):** not started and not yet specified in-repo. Do not begin without explicit approval.

**Completed**

- Phase A foundation: Drift schema v1, DAOs, repositories, Riverpod DI, recovery skeleton (`1.1.0+18`).
- Phase B filesystem tools and review hardening: sandbox contract, temp backend, symlink safety, snapshots/rollback, schema v2/v3 (`1.2.0+19`), merged in PR #4 (`b3ea857`).
- Phase C1 implementation (`98b396d`) and review fixes (`972fbff`, `e8a3f63`): understanding approval/correction/cancellation, bounded execution, tool-call persistence, permission modes, cancellation handling, DI wiring.
- Published C1 review commits (pushed to `origin/feat/phase-c-agent-loop`, head `c940abc`; PR #5 open, not merged):
  - `cb9f15f` — cancellation guards after approval and before execution; persist resolved (non-pending) approval state when cancelled before execution.
  - `ef66e02` — invalid-argument tool calls complete with `not_required` (never `pending`); regression test added.
  - `81ff7c5` — added root `AGENTS.md` and `HANDOFF.md` project operating/handoff rules.
  - `4e969ba` — a cancellation that surfaces as an `InferenceEngineException` is reported as `cancelled`, not `failed`; regression test added.
  - `650e063` — handoff/docs update for the pushed state.
  - `ab08ebf` — re-check cancellation after a tool finishes (cancelling during the final allowed tool reports `cancelled`, not the `maxSteps` failure); unexpected permission-callback errors finalize the tool call as denied/completed and fail the task instead of being treated as cancellation; two regression tests.
  - `c940abc` — handoff update reflecting the published C1 state and review fixes.
- Additional local C1 review fixes (validated, **not pushed**):
  - `0bcb208` — initial final-answer cancellation race fix (`_raceWithCancel`, `_completionCommitted`, `onlyIfActive` on `markCompleted`/`markCancelled`).
  - Uncommitted working-tree fix on top of `0bcb208` — resolved Race A (single-statement atomic `markCompleted` in `AgentTaskDao`/`AgentTaskRepository` + inspecting committed DB state on zero-row updates so SQLite decides the single terminal winner), Race B (preserving committed terminal state on `TASK_COMPLETED` event failure while rethrowing the error honestly; `onlyIfActive` opt-in support across `AgentTaskRepository` status methods), and E1 (`AgentEventRepository.appendIfAbsent` inside a single `_dao.transaction(...)` for atomic duplicate-free terminal event insertion); 6 new deterministic tests (4 in `agent_runner_test.dart`, 2 in `agent_event_repository_test.dart`).

**In progress**

- PR #5 is open; published head is `c940abc`. Local HEAD is `0bcb208`, with uncommitted Race A / Race B fixes on top (validated, not committed or pushed). Review/merge is pending.

**Not started**

- Android SAF workspace backend and permission-review UI.
- Chat UI, History, Settings, and startup wiring of `RecoveryService`.
- Background/foreground-service execution and startup recovery invocation.
- Final-result validation and the full 11-table domain schema from `APPLICATION_ARCHITECTURE.md` / `DATABASE_DESIGN.md`.
- Phase C2 and later.

**Known limitations / unresolved issues**

- No Android device or emulator is available; native Kotlin runtime behavior is not verified.
- C1 temporary safety policy: even in `autonomous` mode, `destructive`, `sensitive`, and `external` tools require explicit approval (only `safe` tools auto-approve). This is intentional until enforceable task-scope grants exist.
- Only the temporary-directory filesystem backend exists; no SAF backend.
- `RecoveryService` is implemented but not invoked at app startup.
- Phase B rollback does not remove newly created files/directories; TOCTOU residual documented in `PHASE_B_FILESYSTEM_TOOLS.md`.
- `README.md` "Current Implementation Status" is stale (it still says the agent loop is not implemented). `CHANGELOG.md` is the current record.
- `requiredByOperation` appears in `organize_files` schema; it must be stripped before strict external schema validation in a later phase.

---

## C. Git Status

Verified on 2026-12-07:

| Item | Value |
| :--- | :--- |
| Branch | `feat/phase-c-agent-loop` |
| Published remote HEAD | `c940abc` — C1 implementation + review fixes pushed; PR #5 open, not merged |
| Local HEAD | `0bcb208` — initial final-answer cancellation race fix (`ahead 1` of `origin/feat/phase-c-agent-loop`) |
| Uncommitted changes | Race A / Race B finalization fixes + 4 deterministic regression tests + `HANDOFF.md` / `CHANGELOG.md` updates (validated, not committed) |
| Ahead/behind upstream | Ahead by **1** (`0bcb208`); not behind |
| Ahead of `origin/main` | 11 commits (10 published for PR #5 + `0bcb208`) |
| PR | #5 — https://github.com/Giedel/latentspace-app/pull/5 |
| Remote | `origin` = https://github.com/Giedel/latentspace-app.git |
| Untracked files | `phase-b.patch` (~286 KB) — **do not delete or overwrite** |
| Stash | none |
| Worktrees | single worktree at the repository path |

Verified on 2026-12-07: `origin/feat/phase-c-agent-loop` is at `c940abc`, local HEAD is `0bcb208`, and `origin/main` is at `b3ea857`. Re-confirm with `git log -1`, `git status -sb`, and `git rev-list --count` before acting.

---

## D. Recent Work

| Commit | What changed | Why | Key files / notes |
| :--- | :--- | :--- | :--- |
| `ab08ebf` | Re-check cancellation after a tool finishes so final-step cancellation is `cancelled`; wrap unexpected permission-callback errors so records finalize as denied/failed and the task fails (distinct from cancellation). Regression tests added. | Correct task outcome and record consistency at the step limit and on callback failure. | `lib/core/ai/agent/agent_runner.dart`, `test/core/ai/agent/agent_runner_test.dart`, `CHANGELOG.md` |
| `4e969ba` | Treat a cancellation-induced `InferenceEngineException` from the inference stream as cancellation (`_TaskCancelledSignal`) instead of letting `runTask` mark the task failed; regression test injects the error after `cancelActiveTask()`. | A user cancel could be recorded as a task failure. | `lib/core/ai/agent/agent_runner.dart`, `test/core/ai/agent/agent_runner_test.dart`, `CHANGELOG.md` |
| `81ff7c5` | Add root `AGENTS.md` and `HANDOFF.md`. | Establish project-wide agent operating and handoff rules. | `AGENTS.md`, `HANDOFF.md` |
| `ef66e02` | Initialize tool-call approval state to `not_required`; set `pending` only when permission is actually requested; invalid-argument calls complete non-pending. Regression test added. | Prevent a schema-invalid tool call from finishing with `approval_state = pending`. | `lib/core/ai/agent/agent_runner.dart`, `test/core/ai/agent/agent_runner_test.dart`, `CHANGELOG.md` |
| `cb9f15f` | Add cancellation guards after permission approval, around approval-state persistence, and immediately before execution; persist a resolved non-pending state on pre-execution cancellation; tests for post-approval and approval-persistence cancellation. | A cancellation could still allow a tool to run, or could leave a `pending` record. | `lib/core/ai/agent/agent_runner.dart`, `test/core/ai/agent/agent_runner_test.dart`, `CHANGELOG.md` |
| `e8a3f63` | Reset the LiteRT conversation after each generation; preserve `stepsUsed` on cancel. | Keep `generate(prompt)` stateless across steps/tasks without changing the `InferenceEngine` contract. | `android/.../InferenceChannelHandler.kt`, agent tests |
| `972fbff` | Address C1 independent review findings. | Correctness and consistency of the agent loop. | agent runner/tests |
| `98b396d` | Implement Phase C1 `AgentRunner`, permission modes, prompt building, response parsing, tool-call recording, DI. | Connect inference, understanding approval, permissions, and filesystem tools. | `lib/core/ai/agent/*`, `lib/core/services/service_providers.dart`, `lib/core/database/repositories/settings_repository.dart` |
| `b3ea857` | Merge PR #4 (Phase B). | Land the filesystem tool layer on `main`. | Merge commit |
| `81c9a6f` | Persist `file_snapshots.creation_order` across `VACUUM`. | Deterministic newest-first rollback when timestamps tie. | `file_snapshot_dao.dart`, schema migration |

Phase A and Phase B details (scope, files, tests) are recorded in `CHANGELOG.md` and `docs/architecture/PHASE_A_FOUNDATION.md` / `PHASE_B_FILESYSTEM_TOOLS.md`.

---

## E. Next Steps

Ordered; do not skip authorization boundaries.

1. **Verify state** with `git status -sb`, `git log --oneline -8`, and `git rev-list --count` — published head is `c940abc`; local adds the final-answer cancellation race fix commit. Confirm `phase-b.patch` is untouched.
2. **With explicit authorization**, push the new local commits (no force-push) so PR #5 reflects them. Do not push, merge, or create PRs otherwise.
3. **Review PR #5 end-to-end** (full diff, not just the latest commit). Focus on:
   - cancellation windows and that no tool runs after cancellation before execution;
   - approval-state consistency (no `pending` after completion/cancellation);
   - permission boundaries and the temporary C1 policy;
   - task/event/tool-call record consistency and `stepsUsed`;
   - Phase A/B behavior remaining intact.
4. **Address review findings** on the same branch with small local commits. Re-run validation after each logical change. Do not amend published commits; do not force-push.
5. **Do not start C2+** until explicitly approved and scoped.
6. **Update this handoff** after each milestone, validation run, commit, or when stopping.

**Files/areas to inspect for C1 work**

- `lib/core/ai/agent/agent_runner.dart` (loop, cancellation, approval state, events)
- `lib/core/ai/agent/agent_prompt_builder.dart`, `agent_response.dart`, `agent_runner_models.dart`, `agent_status.dart`
- `lib/core/ai/agent/tools/` (`tool_executor.dart`, `tool_permissions.dart`, filesystem tools)
- `lib/core/services/service_providers.dart`
- `lib/core/database/repositories/settings_repository.dart`
- `test/core/ai/agent/**`

**Required validation**

- `flutter analyze`
- `flutter test`
- Build (`flutter build apk --debug`) only if the task requires or claims build success.

**Conditions for considering C1 complete**

- PR #5 reviewed and approved.
- `flutter analyze` clean and the full test suite passing.
- No regression in Phase A/B tools, filesystem safety, or snapshots.
- Cancellation and approval-state invariants verified by tests.
- Documentation/handoff updated.

**Blockers**

- No Android device/emulator for native/runtime verification.
- No SAF backend and no permission-review UI yet.
- No approved scope for C2+.

**Must not change without explicit approval**

- Cancellation guarantees and approval-state persistence semantics.
- Permission policy (including the temporary non-safe approval requirement).
- Filesystem path/symlink safety and snapshot integrity.
- Phase A/B behavior and schema compatibility.
- `phase-b.patch`.

---

## F. Important Decisions (do not accidentally reverse)

1. **Offline-first, on-device only.** No cloud inference or cloud data storage.
2. **AI drafts; the user approves.** The long-term workflow requires review/approval before domain mutations; nothing is committed to domain tables before approval.
3. **Temporary C1 permission policy.** Even `autonomous` requires explicit approval for `destructive`/`sensitive`/`external` tools until enforceable task-scope grants exist. Only `safe` tools auto-approve. Do not weaken this.
4. **Backend-independent filesystem.** Tools depend on `SandboxFileSystem`, not the temporary backend. The SAF backend must implement the same contract without leaking absolute URIs into tools.
5. **Schema version 3.** WAL + foreign keys; `file_snapshots.kind` (v2) and `creation_order` (v3). Use `dart run build_runner build` after schema/DAO changes.
6. **Deterministic snapshot rollback.** Order by `createdAt` then `creation_order`; newest-first task rollback. Rollback restores captured content and does not remove newly created entries.
7. **Single active agent task.** `AgentRunner` rejects concurrent `runTask` calls; cancellation is cooperative (in-flight tools are allowed to finish).
8. **Approval-state invariant.** A completed, cancelled, or permission-failed tool call must not retain `pending`; invalid arguments resolve to `not_required`, and unexpected permission-callback errors resolve to `denied`.
9. **Git safety.** Local commits only; no push/merge/PR/amend/published-history rewrite without explicit authorization.
10. **Preserve `phase-b.patch`.** It is untracked and must not be deleted or overwritten.

---

## G. Validation Status

**Verified on 2026-12-07 (uncommitted Race A / Race B fixes on top of `0bcb208`)**

- `flutter analyze` → **No issues found.**
- `flutter test` → **227/227 tests passed, 0 failed.** Breakdown: 187 pre-C1 tests + 38 C1 agent tests (`agent_response_test.dart` 7, `agent_runner_test.dart` 31) + 2 `AgentEventRepository.appendIfAbsent` tests. Includes deterministic `Completer`-based regressions for Race A, Race B, zero-row conditional updates, repeated terminal updates, and atomic concurrent `appendIfAbsent`.
- `git diff --check` → clean.

**Not verified for the current HEAD**

- `flutter build apk --debug` — not run for the C1 HEAD. The last verified build was Phase B at `1.2.0+19` (219,076,283 bytes, SHA-256 `9266f57febe49644f6dc85e3f0f032fcbb674e0379564f137365de547fe9d036`). Do not assume that APK represents Phase C1.
- Android device/emulator testing — **not performed** (none available). Native Kotlin inference behavior is unverified at runtime.
- Android SAF workspace backend — not implemented, so not tested.

**Reporting rule**

Only report a command as successful when its actual result was observed in the current session. Clearly state anything unverified.
