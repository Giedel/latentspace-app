# LatentSpace — Project Handoff

> Working document for AI coding agents. It describes the **actual** current state.
> Always re-verify Git facts before acting: `git status -sb`, `git log --oneline -10`.

Last reviewed: **2026-12-07** (repository inspected by an agent; HANDOFF.md correction committed as `5076d59dc6d91e4efee76dda33a31c5cce6f8f57`.)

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

**Current phase:** Phase C — Agent Loop, sub-phase **C2 (Tool Execution & Permission Integration)**, implemented, committed (`365f4c6`), and open for review in PR #6. Branch HEAD advanced to `5076d59` (`5076d59dc6d91e4efee76dda33a31c5cce6f8f57`) by the documentation commit `docs: update C2 handoff status`.
Phase A, Phase B (PR #4, `b3ea857`), and Phase C1 (PR #5, `9b81a72`) are complete and merged to `main`.
**Later C sub-phases (C3, C4):** not started. Do not begin without separate explicit approval.

**Completed**

- Phase A foundation: Drift schema v1, DAOs, repositories, Riverpod DI, recovery skeleton (`1.1.0+18`).
- Phase B filesystem tools and review hardening: sandbox contract, temp backend, symlink safety, snapshots/rollback, schema v2/v3 (`1.2.0+19`), merged in PR #4 (`b3ea857`).
- Phase C1 implementation and review hardening (`98b396d` through `e17d657`: understanding approval/correction/cancellation, bounded execution, tool-call persistence, permission modes, Race A/B/E1/M1/M2 fixes, DI wiring), merged into `main` via PR #5 (`9b81a720556ae573113b459ef208d820ff39e14d`).
- Phase C2 implementation (`365f4c697235a3458c4df0644c2b6c5ea6b50984`, pushed to `origin/feat/phase-c2-tool-permission-integration`, PR #6 open): model-proposed `allowed_tools` on `UnderstandingProposal`, explicit user-selected `UnderstandingDecision.approve(grantedTools:)` restricted to proposed tools (null/empty grants no destructive scope), `ToolPermissionPolicy` scoped autonomous + per-task approval support (with `evaluate()` enforcing per-call approval for `sensitive`/`external`), `ToolPermissionGrant` / `onPermissionDecision` on `AgentRunner`, and 10 new C2 tests. No permission UI exists yet.

**In progress**

- PR #6 (`feat: integrate Phase C2 task-scoped tool permissions`) is open on `feat/phase-c2-tool-permission-integration` and awaiting independent review and merge approval.

**Not started**

- Android SAF workspace backend and permission-review UI.
- Chat UI, History, Settings, and startup wiring of `RecoveryService`.
- Background/foreground-service execution and startup recovery invocation.
- Final-result validation and the full 11-table domain schema from `APPLICATION_ARCHITECTURE.md` / `DATABASE_DESIGN.md`.
- Phase C3 and Phase C4.

**Known limitations / unresolved issues**

- No Android device or emulator is available; native Kotlin runtime behavior is not verified.
- Autonomous-mode scope boundary: model-proposed `allowed_tools` are proposals only and do not grant permission on their own. `autonomous` mode auto-approves `safe` tools and `destructive` tools only when explicitly selected by the user via `UnderstandingDecision.approve(grantedTools:)` AND present in `allowed_tools`; out-of-scope/unproposed `destructive` tools and all `sensitive` / `external` tools still require explicit per-call user confirmation. Per-task `allowForTask` caching applies to `destructive` tools for that task only (`sensitive` / `external` always require per-call confirmation). No permission UI exists yet.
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
| Branch | `feat/phase-c2-tool-permission-integration` |
| Published HEAD (local & `origin`) | `5076d59dc6d91e4efee76dda33a31c5cce6f8f57` (`5076d59`) |
| Base commit (`main`) | `9b81a720556ae573113b459ef208d820ff39e14d` (`9b81a72`) — PR #5 merge commit |
| Working tree | Clean (no pending application code, test, or documentation changes; `phase-b.patch` remains untracked) |
| PR #6 status | **OPEN / MERGEABLE / CLEAN** — https://github.com/Giedel/latentspace-app/pull/6 (`feat/phase-c2-tool-permission-integration` @ `5076d59` → `main` @ `9b81a72`) |
| Remote | `origin` = https://github.com/Giedel/latentspace-app.git |
| Untracked files | `phase-b.patch` (~286 KB) — **do not delete or overwrite** |
| Stash | none |
| Worktrees | single worktree at the repository path |

Verified on 2026-12-07: `origin/main` and local `main` are at `9b81a72`, and `feat/phase-c2-tool-permission-integration` (local and `origin`) is at `5076d59` (`5076d59dc6d91e4efee76dda33a31c5cce6f8f57`). Re-confirm with `git log -1`, `git status -sb`, and `git rev-list --count` before acting.

---

## D. Recent Work

| Commit | What changed | Why | Key files / notes |
| :--- | :--- | :--- | :--- |
| `365f4c6` | Implement Phase C2 task-scoped tool permissions, per-task approval caching, policy-level `sensitive`/`external` enforcement, and 10 new tests. | Enforce user-selected task scope in autonomous mode without letting model-proposed tools self-approve, and support `allowOnce`/`allowForTask`/`deny`. | `agent_runner.dart`, `agent_response.dart`, `agent_runner_models.dart`, `agent_prompt_builder.dart`, `tool_permissions.dart`, `tool_executor.dart`, tests |
| `9b81a72` | Merge PR #5 (`feat/phase-c-agent-loop` @ `e17d657`). | Land Phase C1 agent loop and review fixes on `main`. | Merge commit |
| `e17d657` | Guard `RecoveryService` updates with `onlyIfStatusIn: active` (M1) and align `AgentRunner._failTask` with persisted DB state (M2). | Prevent recovery from overwriting completed tasks and keep failed-task return values consistent with DB. | `recovery_service.dart`, `agent_runner.dart`, tests |
| `6e1a0d9` | Close final-answer completion/cancellation and terminal-event concurrency races (Race A, Race B, E1). | Single atomic `markCompleted`, preserve committed completion on event error, atomic `AgentEventRepository.appendIfAbsent`. | `agent_task_dao.dart`, `agent_task_repository.dart`, `agent_event_repository.dart`, `agent_runner.dart`, tests |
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

1. **Finish PR #6 review** on `feat/phase-c2-tool-permission-integration` (`5076d59`, https://github.com/Giedel/latentspace-app/pull/6). Confirm `phase-b.patch` remains untouched.
2. **Address any PR #6 review findings** on the same branch with small, validated commits (keeping mandatory understanding approval, `require_permission` default, policy-level `sensitive`/`external` per-call enforcement, sandbox/symlink safety, cancellation guarantees, and single-active-task protection intact).
3. **Await explicit merge approval** before merging PR #6 into `main`.
4. **Do not start Phase C3 or C4** without separate explicit approval.
5. **Do not push, create PRs, or merge** without explicit authorization.
6. **Update this handoff** after each milestone, validation run, commit, or when stopping.

**Files/areas to inspect for C2 work**

- `lib/core/ai/agent/agent_runner.dart` (loop, understanding/grant confirmation, cancellation, approval state, events)
- `lib/core/ai/agent/agent_prompt_builder.dart`, `agent_response.dart`, `agent_runner_models.dart`, `agent_status.dart`
- `lib/core/ai/agent/tools/` (`tool_executor.dart`, `tool_permissions.dart`, filesystem tools)
- `lib/core/services/service_providers.dart`
- `lib/core/database/repositories/settings_repository.dart`
- `test/core/ai/agent/**`

**Required validation**

- `flutter analyze`
- `flutter test`
- Build (`flutter build apk --debug`) only if the task requires or claims build success.

**Conditions for considering C2 complete**

- PR #6 reviewed, approved, and merged to `main`.
- `flutter analyze` clean and the full test suite passing.
- No regression in Phase A/B/C1 tools, filesystem safety, or snapshots.
- Permission-scope, cross-task isolation, cancellation, and approval-state invariants verified by tests.
- Documentation/handoff updated.

**Blockers**

- No Android device/emulator for native/runtime verification.
- No SAF backend and no permission-review UI yet.
- No approved scope for C3+.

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
3. **Phase C2 permission policy.** Mandatory understanding approval is always required before execution; model-proposed `allowed_tools` are proposals only and never grant permission on their own. `require_permission` (default) requires explicit approval for `destructive`, `sensitive`, and `external` tools; `autonomous` auto-approves `safe` tools and `destructive` tools only when both proposed in `allowed_tools` and explicitly granted by the user via `UnderstandingDecision.approve(grantedTools: ...)`. `ToolPermissionPolicy.evaluate()` enforces explicit per-call user approval for `sensitive` and `external` tools regardless of policy sets or `allowForTask`, and `taskApprovedTools` never carries over across tasks. Do not weaken these rules.
4. **Backend-independent filesystem.** Tools depend on `SandboxFileSystem`, not the temporary backend. The SAF backend must implement the same contract without leaking absolute URIs into tools.
5. **Schema version 3.** WAL + foreign keys; `file_snapshots.kind` (v2) and `creation_order` (v3). Use `dart run build_runner build` after schema/DAO changes.
6. **Deterministic snapshot rollback.** Order by `createdAt` then `creation_order`; newest-first task rollback. Rollback restores captured content and does not remove newly created entries.
7. **Single active agent task.** `AgentRunner` rejects concurrent `runTask` calls; cancellation is cooperative (in-flight tools are allowed to finish).
8. **Approval-state invariant.** A completed, cancelled, or permission-failed tool call must not retain `pending`; invalid arguments resolve to `not_required`, and unexpected permission-callback errors resolve to `denied`.
9. **Git safety.** Local commits only; no push/merge/PR/amend/published-history rewrite without explicit authorization.
10. **Preserve `phase-b.patch`.** It is untracked and must not be deleted or overwritten.

---

## G. Validation Status

**Verified on 2026-12-07 (committed Phase C2 `365f4c6` on `feat/phase-c2-tool-permission-integration`, PR #6; branch HEAD now `5076d59` after documentation commit `5076d59dc6d91e4efee76dda33a31c5cce6f8f57`)**

- `flutter analyze` → **No issues found.**
- `flutter test` → **241/241 tests passed, 0 failed.** Breakdown: 231 merged Phase C1 baseline + 10 new Phase C2 tests (`agent_response_test.dart` +1, `tool_executor_test.dart` +2, `agent_runner_test.dart` +7).
- `git diff --check` → clean.

**Not verified for the current HEAD (`5076d59`)**

- `flutter build apk --debug` — not run for the C2 HEAD `5076d59`. The last verified build was Phase B at `1.2.0+19` (219,076,283 bytes, SHA-256 `9266f57febe49644f6dc85e3f0f032fcbb674e0379564f137365de547fe9d036`). Do not assume that APK represents Phase C2.
- Android device/emulator testing — **not performed** (none available). Native Kotlin inference behavior is unverified at runtime.
- Android SAF workspace backend — not implemented, so not tested.

**Reporting rule**

Only report a command as successful when its actual result was observed in the current session. Clearly state anything unverified.
