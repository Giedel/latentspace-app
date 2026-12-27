# AI Runtime Test Removal Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Remove every user-facing and runtime-test-only component of AI Runtime Test while preserving shared inference, model loading, model management, chat, agent inference, and diagnostics.

**Architecture:** Delete the dedicated testing feature, remove its Home and Settings entry points and AppStrings constants, remove the runtimeTest coordinator enum value and runtime-test-only test assertion, and reconcile documentation. Keep InferenceCoordinator, InferenceEngine, LiteRtEngine, ModelDescriptor, ModelFileManager, model repository infrastructure, native runtime channels, and chat/agent callers unchanged except for corrected shared-inference documentation.

**Tech Stack:** Flutter, Dart, Riverpod, Drift, LiteRT-LM platform channels

**Spec:** User request: "Complete AI Runtime Test Removal" dated 2026-12-27.

## Global Constraints

- Preserve `InferenceCoordinator`, `InferenceEngine`, model loading and unloading, model configuration and runtime management, normal chat and agent inference, and useful diagnostic logging.
- Preserve internal developer testing capabilities and shared model-management infrastructure that are independent of the removed UI.
- Do not remove shared infrastructure merely because it was previously used by AI Runtime Test.
- Remove every user-facing AI Runtime Test entry, route reference, navigation link, state, model, prompt, and exclusively covering test.
- Historical changelog entries remain append-only and may continue to describe past behavior; do not rewrite historical history.

## Review Focus

- User opens Home or Settings: neither page shows or links an AI Runtime Test item.
- Deep navigation or stale imports: no production file imports `AiRuntimeTestPage`, `AiRuntimeTestNotifier`, or `AiRuntimeTestState`.
- Shared inference: Chat and Agent Tasks still use `inferenceCoordinatorProvider`; cancellation and model load/unload behavior remain intact.
- Model management: model descriptors, model file import/list/delete infrastructure, and repository tables remain available.
- Documentation: no current README/application inventory or architecture description presents AI Runtime Test as an available feature.

---

### Task 1: Add a user-facing removal regression test

**Files:**
- Modify: `test/features/home/dashboard_test.dart`
- Modify: `test/features/settings/settings_page_test.dart`
- Test: `test/features/home/dashboard_test.dart`
- Test: `test/features/settings/settings_page_test.dart`

**Interfaces:**
- Consumes: Existing `HomePage` and `SettingsPage` widget test harnesses.
- Produces: Regressions asserting that no text or entry named AI Runtime Test/Local AI runtime is present.

- [ ] **Step 1: Read the existing Home and Settings widget test setup.**

Read:
- `test/features/home/dashboard_test.dart`
- `test/features/settings/settings_page_test.dart`

- [ ] **Step 2: Add a Home regression test that pumps `HomePage` and asserts `find.text(AppStrings.aiRuntimeTitle)` finds nothing.**

Use the existing test harness and provider overrides in `dashboard_test.dart`; do not add test-only production APIs.

- [ ] **Step 3: Add a Settings regression test that pumps `SettingsPage` and asserts `find.text(AppStrings.aiRuntimeTest)` finds nothing.**

Use the existing test harness and provider overrides in `settings_page_test.dart`; do not add test-only production APIs.

- [ ] **Step 4: Run both test files and verify they fail only because the entries still exist.**

Run: `flutter test test/features/home/dashboard_test.dart test/features/settings/settings_page_test.dart --reporter=compact`

Expected: one or both new assertions fail with the runtime-test text present.

### Task 2: Remove Home and Settings navigation

**Files:**
- Modify: `lib/features/home/pages/home_page.dart`
- Modify: `lib/features/settings/pages/settings_page.dart`
- Modify: `lib/core/constants/app_strings.dart`
- Test: `test/features/home/dashboard_test.dart`
- Test: `test/features/settings/settings_page_test.dart`

**Interfaces:**
- Consumes: Existing Home and Settings widgets.
- Produces: Pages with no AI Runtime Test import, method, route, card, or settings entry.
- Removes: `AppStrings.aiRuntimeTitle`, `AppStrings.aiRuntimeDescription`, `AppStrings.openAiRuntimeTest`, and `AppStrings.aiRuntimeTest`.

- [ ] **Step 1: Remove the runtime-test imports and navigation methods from Home and Settings.**

Delete the `ai_runtime_test_page.dart` imports and `openAiRuntimeTest` / `_openAiRuntimeTest` methods.

- [ ] **Step 2: Remove the runtime-test card from Home and runtime-test settings entry from Settings.**

Delete only the dedicated UI blocks and leave neighboring navigation unchanged.

- [ ] **Step 3: Remove all four runtime-test-specific `AppStrings` constants.**

Delete `aiRuntimeTitle`, `aiRuntimeDescription`, `openAiRuntimeTest`, and `aiRuntimeTest`.

- [ ] **Step 4: Run the two widget test files and verify the regressions pass.**

Run: `flutter test test/features/home/dashboard_test.dart test/features/settings/settings_page_test.dart --reporter=compact`

Expected: PASS.

### Task 3: Remove runtime-test state, controller, page, and dedicated tests

**Files:**
- Delete: `lib/features/testing/pages/ai_runtime_test_page.dart`
- Delete: `lib/features/testing/models/ai_runtime_test_state.dart`
- Delete: `lib/features/testing/controllers/ai_runtime_test_controller.dart`
- Delete: `test/features/testing/ai_runtime_test_screen_test.dart`
- Delete: `test/features/testing/ai_runtime_test_deduplication_test.dart`

**Interfaces:**
- Consumes: No production caller after Tasks 1 and 2.
- Produces: No `AiRuntimeTestPage`, `AiRuntimeTestNotifier`, `AiRuntimeTestState`, or provider.

- [ ] **Step 1: Delete the three runtime-test-only implementation files.**

Remove the page, state, and controller files and leave shared model/runtime directories intact.

- [ ] **Step 2: Delete the two test files that exclusively cover AI Runtime Test.**

Remove `ai_runtime_test_screen_test.dart` and `ai_runtime_test_deduplication_test.dart`.

- [ ] **Step 3: Remove the empty `lib/features/testing/` feature directory if no file remains.**

Delete only the resolved empty testing directories; do not remove unrelated directories.

- [ ] **Step 4: Search for runtime-test symbols and verify no production or test import remains.**

Run: `rg -n "AiRuntime|aiRuntime|AI Runtime Test|runtime test|runtimeTest" lib test`

Expected: no result from the dedicated feature, except no shared runtime test references.

### Task 4: Remove the runtimeTest inference operation kind

**Files:**
- Modify: `lib/core/ai/runtime/inference_coordinator.dart`
- Modify: `test/core/ai/runtime/inference_coordinator_test.dart`
- Test: `test/core/ai/runtime/inference_coordinator_test.dart`

**Interfaces:**
- Produces: `InferenceOperationKind` containing only `chat` and `agentTask`.
- Preserves: `InferenceCoordinator`, queued generation, cancellation, and model load/unload methods.

- [ ] **Step 1: Change `InferenceOperationKind` from `{ chat, agentTask, runtimeTest }` to `{ chat, agentTask }`.**

Remove the runtime-test enum value only.

- [ ] **Step 2: Update the coordinator class comment to state that Chat and Agent Tasks share the coordinator.**

Remove the inaccurate statement that AI Runtime Test uses the service.

- [ ] **Step 3: Remove the runtime-test-only enum assertion from `inference_coordinator_test.dart`.**

Keep assertions for `chat` and `agentTask`.

- [ ] **Step 4: Run the coordinator test file.**

Run: `flutter test test/core/ai/runtime/inference_coordinator_test.dart --reporter=compact`

Expected: PASS.

### Task 5: Remove obsolete model-management comments tied only to the test screen

**Files:**
- Modify: `lib/core/database/tables/local_models_table.dart`
- Modify: `lib/core/database/repositories/model_repository.dart`
- Modify: `lib/core/database/app_database.dart`

**Interfaces:**
- Preserves: `LocalModels`, `LocalModel`, `ModelRepository`, `ModelDao`, model registry tables, and file-based model discovery.

- [ ] **Step 1: Update the `LocalModels` comment so it describes a model registry, not a runtime-test source of truth.**

Remove references to “runtime test screen.”

- [ ] **Step 2: Verify no caller requires the model registry for AI Runtime Test.**

Do not delete `LocalModels`, `ModelRepository`, `ModelDao`, or database schema entries because they remain useful model-management infrastructure.

- [ ] **Step 3: Keep shared model file import, descriptor, engine, coordinator, native handlers, and model repository code intact.**

Only remove comments that explicitly tie storage or discovery to the deleted UI.

- [ ] **Step 4: Run database/provider/model tests affected by model infrastructure.**

Run: `flutter test test/core/database test/core/ai/runtime/litert_engine_test.dart --reporter=compact`

Expected: PASS.

### Task 6: Reconcile current documentation and roadmap

**Files:**
- Modify: `README.md`
- Modify: `docs/architecture/AI_RUNTIME_DESIGN.md`
- Modify: `docs/architecture/APPLICATION_ARCHITECTURE.md`
- Modify: `docs/architecture/C4_UNIFIED_ASSISTANT.md`
- Modify: `docs/architecture/PHASE_A_FOUNDATION.md`
- Modify: `docs/roadmap/PROJECT_MILESTONES.md`

**Interfaces:**
- Produces: Current docs that describe Chat/Agent shared inference only and no AI Runtime Test availability.
- Preserves: Historical CHANGELOG entries as append-only records.

- [ ] **Step 1: Remove AI Runtime Test from README feature bullets and the project tree.**

Remove only current availability text; retain shared inference/model management descriptions.

- [ ] **Step 2: Reconcile architecture docs to describe Chat and Agent Tasks as the only coordinator owners.**

Remove runtime-test exceptions, separate-coordinator descriptions, and open runtime-test questions.

- [ ] **Step 3: Update `PHASE_A_FOUNDATION.md` to remove obsolete runtime-test wording.**

Keep it accurate as an implementation-history document.

- [ ] **Step 4: Add an approved removal task to the appropriate active M7 roadmap scope and task dependencies.**

Record an M7 task dependency on shared inference/model management verification and mark it complete only after this plan’s verification passes.

- [ ] **Step 5: Leave historical `CHANGELOG.md` entries unchanged.**

Do not rewrite or remove past changelog history; add a new top entry only if repository convention requires it after verification.

### Task 7: Full removal verification

**Files:**
- Verify repository-wide source and docs.
- Test: focused removal, coordinator, chat/agent, model, and full suite

- [ ] **Step 1: Search all live source and current documentation for obsolete feature references.**

Run:
- `rg -n "AI Runtime Test|AiRuntime|aiRuntime|runtime test|runtimeTest" lib test README.md docs lib`

Expected: no user-facing or obsolete route/controller/state references. Historical `CHANGELOG.md` may contain past mentions and is intentionally excluded.

- [ ] **Step 2: Run focused chat/agent/inference verification.**

Run: `flutter test test/features/chat test/core/ai/agent test/core/ai/runtime test/core/services/service_providers_test.dart --reporter=compact`

Expected: shared inference, chat, agent, and provider behavior pass.

- [ ] **Step 3: Run static analysis and whitespace checks.**

Run: `flutter analyze`
Run: `git diff --check`

Expected: no new analyzer errors; clean diff whitespace.

- [ ] **Step 4: Run the full Flutter test suite if the environment permits.**

Run: `flutter test --reporter=compact`

Expected: PASS, or report exact failures and distinguish unrelated baseline issues.

- [ ] **Step 5: Review the complete diff for accidental shared-inference or model-management deletions.**

Run: `git --no-pager diff --stat`
Run: `git --no-pager diff -- lib/core/ai/runtime lib/core/database lib/features/home lib/features/settings README.md docs/roadmap/PROJECT_MILESTONES.md`

Expected: only removal/regression/documentation changes; no shared infrastructure removed.
