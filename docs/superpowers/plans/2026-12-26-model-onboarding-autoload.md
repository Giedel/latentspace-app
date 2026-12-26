# Model Onboarding and Automatic Loading Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let a user select and install a supported on-device model once, then have LatentSpace load it in the background on later launches with truthful, recoverable status.

**Architecture:** Keep the existing LiteRT-LM engine, shared `InferenceCoordinator`, Riverpod providers, Android app-private model directory, and key/value settings store. Add a bounded, integrity-checked model download path and an app-scoped model lifecycle state; keep model setup in a focused user-facing flow and move raw runtime controls out of ordinary navigation while retaining troubleshooting access.

**Tech Stack:** Flutter/Dart, Riverpod, Drift-backed `SettingsRepository`, existing `http` and `crypto` packages, Android Kotlin platform channels, LiteRT-LM. No new dependency by default.

**Spec:** User request dated 2026-12-26, Missions A–C; repository references: `docs/architecture/AI_RUNTIME_DESIGN.md`, `docs/architecture/C4_UNIFIED_ASSISTANT.md`, and M7 closeout in `docs/roadmap/PROJECT_MILESTONES.md`.

## Global Constraints

- Preserve the existing Chat/Agent `InferenceCoordinator`, `InferenceEngine`, LiteRT-LM implementation, permissions, and local-first behavior.
- Never block the first frame, show a success dialog, or report readiness until native model loading succeeds.
- Download only after an explicit model selection; preserve partial files for resume where the server supports HTTP Range.
- Verify the pinned artifact hash before making a downloaded model selectable; never promote partial or corrupt files.
- Check available disk space and physical-memory compatibility; do not treat virtual/RAM expansion as physical RAM.
- Keep Chat text intact and explain that the assistant is still loading; do not silently discard or falsely complete a request.
- Reuse existing packages and persistence seams; do not add cloud inference or a model marketplace.
- Preserve M7's historical completion; do not invent roadmap task or milestone IDs.
- Record physical-device results only after running them on the connected Realme RMX3085 (Android 13).

## Review Focus

- **Wrong or unavailable artifact:** an HTTP error, unexpected range response, truncated file, or hash mismatch must never become the configured model. Test resume validation, restart fallback, and checksum failure in `model_download_service_test.dart`.
- **Insufficient device resources:** reject setup/load with a plain-language explanation before wasting a large download or starting inference. Test disk headroom and unsupported device profiles in model setup/controller tests.
- **Interrupted setup or startup:** a process stop during transfer/loading must leave a safe recoverable state and must not block app launch. Test a partial file followed by resume and a failed startup load followed by retry.
- **Chat submitted while loading:** keep the draft and show a clear not-ready state; do not create a false successful assistant result. Test the controller/composer path while model state is loading.
- **Shared runtime and permissions:** model readiness must not create a second production engine/coordinator or weaken any permission policy. Test app-provider wiring and retain the existing permission regression suite unchanged.

---

### Task 1: Verify the Current Release Baseline on the Connected Device

**Files:**
- Modify only after observing current behavior: `README.md`, `docs/architecture/AI_RUNTIME_DESIGN.md`
- No application-source changes in this task.

**Interfaces:**
- Consumes: current Android debug build and connected device `RMX3085`, Android 13.
- Produces: an observed device baseline that replaces only claims proven stale by this run.

- [ ] **Step 1: Build and install the current Android debug app** using `/root/development/flutter/bin/flutter build apk --debug` and the installed APK on the connected RMX3085.
- [ ] **Step 2: Smoke-test launch and primary navigation** with no model assumed present; record whether the app opens, remains responsive, and exposes the current runtime-test shortcut.
- [ ] **Step 3: Update historical-environment wording only where the new observation proves it stale.** Keep M7's 2026-12-25 closeout unchanged; update current README/runtime hardware status to distinguish device availability from completed inference verification.
- [ ] **Step 4: Check documentation whitespace** with `git diff --check`.

### Task 2: Define and Verify the Supported Model Artifact

**Files:**
- Create: `lib/core/ai/runtime/model_manager/supported_model.dart`
- Create: `lib/core/ai/runtime/model_manager/model_catalog.dart`
- Test: `test/core/ai/runtime/model_catalog_test.dart`
- Reference: `docs/architecture/AI_RUNTIME_DESIGN.md`

**Interfaces:**
- Produces `SupportedModel` metadata for one initial LiteRT-LM model: stable ID, user-facing name, HTTPS artifact URI, exact byte size, SHA-256, license/terms URI, and tested device requirements.
- Produces `ModelCatalog.models` as an immutable list of supported selections.

- [ ] **Step 1: Verify the exact Gemma 4 E2B IT `.litertlm` bundle, source access terms, immutable artifact location, size, checksum, and target-device requirements** against official or otherwise explicitly approved sources. The architecture document names Gemma 4 E2B IT but does not pin a downloadable bundle or checksum. If these facts cannot be verified, stop before enabling download and retain SAF import as the recovery path.
- [ ] **Step 2: Write catalog tests** asserting that the selected metadata is complete, HTTPS-only, has a valid SHA-256 and positive size, and does not advertise a model for an unsupported device profile.
- [ ] **Step 3: Run `flutter test test/core/ai/runtime/model_catalog_test.dart`** and confirm the tests fail before implementation.
- [ ] **Step 4: Implement the immutable catalog** with only the verified artifact; do not add user-configurable endpoints or multiple speculative models.
- [ ] **Step 5: Re-run the catalog test** and confirm it passes.

### Task 3: Add Resumable, Verified Model Download

**Files:**
- Create: `lib/core/ai/runtime/model_manager/model_download_service.dart`
- Modify: `lib/core/ai/runtime/model_manager/model_file_manager.dart`
- Modify only if a native directory query is needed: `android/app/src/main/kotlin/com/latentspace/app/ModelImportChannelHandler.kt`
- Test: `test/core/ai/runtime/model_download_service_test.dart`
- Test: `test/core/ai/runtime/model_file_manager_test.dart`

**Interfaces:**
- `ModelDownloadProgress` reports received bytes, total bytes, and whether total size is known.
- `ModelDownloadService.download(SupportedModel model, Directory modelDirectory, {required void Function(ModelDownloadProgress) onProgress})` streams to a `.part` file, resumes from its byte offset when valid range support exists, checks final size and SHA-256, then atomically renames to the final `.litertlm` path.
- `ModelFileManager` remains responsible for listing/importing/deleting app-private model files and must surface platform errors instead of silently returning an empty model list.

- [ ] **Step 1: Add HTTP-client tests** for a successful streamed download, progress, valid range resume, server-without-range restart, HTTP failure, truncated response, and incorrect SHA-256. Use a fake `http.Client` and temporary directory; no real network.
- [ ] **Step 2: Run `flutter test test/core/ai/runtime/model_download_service_test.dart`** and confirm the new behavior fails.
- [ ] **Step 3: Implement streaming download with bounded memory** using the existing `http` and `crypto` dependencies. Validate response status/range and available storage before writing. Keep incomplete data under a `.part` name, preserve it for a safe retry, delete it on integrity failure, and expose errors explicitly.
- [ ] **Step 4: Add a platform-directory lookup only if the existing `LiteRtEngine.getDefaultModelDir()` and importer channel cannot provide the path without coupling the downloader to the engine.** Keep downloads and imports in the same private directory.
- [ ] **Step 5: Update `ModelFileManager.listImportedModels()` error handling** so platform failure is distinguishable from a genuinely empty model list; test the failure path.
- [ ] **Step 6: Run both model-file and download tests** and confirm all pass.

### Task 4: Persist Selection and Manage Model Lifecycle

**Files:**
- Create: `lib/core/ai/runtime/model_manager/model_runtime_state.dart`
- Create: `lib/core/ai/runtime/model_manager/model_runtime_controller.dart`
- Modify: `lib/core/services/service_providers.dart`
- Modify: `lib/core/database/repositories/settings_repository.dart`
- Modify: `lib/main.dart` or `lib/app.dart` to trigger initialization after the first frame
- Test: `test/core/ai/runtime/model_runtime_controller_test.dart`
- Test: `test/core/database/repositories/settings_repository_test.dart`

**Interfaces:**
- `ModelRuntimeStatus`: `checking`, `needsSetup`, `downloading`, `loading`, `ready`, or `failed`.
- `ModelRuntimeState` carries the selected model name, transfer progress where applicable, and a safe user-facing error/retry action; it never stores raw model prompts or personal data.
- `modelRuntimeControllerProvider` owns app-scoped startup detection and loading through the existing `inferenceCoordinatorProvider`.
- `SettingsRepository` persists and reads one validated selected-model ID; the existing `LocalModels` table remains unchanged unless tests prove it is required.

- [ ] **Step 1: Write controller tests** for missing selection, invalid/missing model file, successful background load, no ready state before `loadModel` completes, startup failure, retry success, and no duplicate load from repeated initialization.
- [ ] **Step 2: Run the controller tests** and confirm they fail before implementation.
- [ ] **Step 3: Add a validated selected-model setting** through the existing key/value repository; do not add a database migration for a single selected ID.
- [ ] **Step 4: Implement app-scoped lifecycle state** that checks configuration/file integrity, validates device and storage constraints, and calls the shared inference coordinator. Keep the operation asynchronous and idempotent; do not show dialogs on successful load.
- [ ] **Step 5: Trigger startup initialization after the first frame** without blocking `main()` or preventing non-AI pages from opening. Surface failures in app state with cause-specific, content-free guidance and retry.
- [ ] **Step 6: Run the controller, repository, and `inference_coordinator` tests** and confirm they pass.

### Task 5: Connect First-Run Setup and Chat Readiness; Remove Normal Runtime Controls

**Files:**
- Create: `lib/features/model_setup/pages/model_setup_page.dart`
- Create: `lib/features/model_setup/widgets/model_option_tile.dart`
- Modify: `lib/features/home/pages/home_page.dart`
- Modify: `lib/features/settings/pages/settings_page.dart`
- Modify: `lib/features/chat/controllers/chat_controller.dart`
- Modify: `lib/features/chat/models/chat_state.dart`
- Modify: `lib/features/shell/widgets/assistant_composer.dart`
- Modify: `lib/features/shell/widgets/assistant_overlay.dart`
- Test: `test/features/model_setup/model_setup_page_test.dart`
- Test: `test/features/home/dashboard_test.dart`
- Test: `test/features/settings/settings_page_test.dart`
- Test: `test/features/chat/chat_controller_reliability_test.dart`
- Test: `test/features/shell/assistant_session_test.dart`

**Interfaces:**
- Setup reads `modelRuntimeControllerProvider` and offers only models from `ModelCatalog`; selecting one starts its download automatically and displays progress, cancel/retry, storage, and failure guidance.
- The normal app exposes a friendly setup/status entry, not raw runtime details. Advanced import and runtime diagnostics remain reachable from a clearly labeled troubleshooting section.
- Chat can send only when model state is `ready`; during setup/loading it keeps the draft intact and clearly explains the current state. It does not auto-replay a consequential or previously failed request.

- [x] **Step 1: Write widget/controller regression tests** for the missing-model setup entry, selection-starts-download, visible progress, retry after failure, removal of Home/ordinary Settings runtime-test shortcuts, troubleshooting access, and draft retention when Chat is not ready. Also assert that Home does not say the assistant is ready while model state is `checking`, `needsSetup`, `downloading`, `loading`, or `failed`.
- [x] **Step 2: Run the targeted tests** and confirm the new expectations fail.
- [x] **Step 3: Implement the smallest setup route** using existing theme tokens and current navigation; keep Home and other non-AI features usable while setup is incomplete.
- [x] **Step 4: Replace the Home runtime shortcut and ordinary Settings entry** with model setup/status. Keep advanced diagnostics/import reachable only from troubleshooting.
- [x] **Step 5: Gate Chat submission on runtime state** and show an explicit loading/not-ready status in the composer. Preserve the typed draft and do not create a successful assistant result until inference actually runs.
- [x] **Step 6: Run all listed focused widget/controller tests** and confirm the new path passes without weakening existing permission tests.

### Task 6: Full Verification and Physical Acceptance

**Files:**
- Update only after evidence: `README.md`, `docs/architecture/AI_RUNTIME_DESIGN.md`, `CHANGELOG.md`
- No new source files unless a test exposes a missing required behavior.

- [x] **Step 1: Run focused model-manager, startup, Chat, Home, Settings, and assistant-overlay tests.**
- [x] **Step 2: Run `/root/development/flutter/bin/flutter analyze`.**
- [x] **Step 3: Run `/root/development/flutter/bin/flutter test --reporter=compact`.**
- [x] **Step 4: Run `/root/development/flutter/bin/flutter build apk --debug` and install on the connected RMX3085.**
- [ ] **Step 5: On device, test first-run selection, storage rejection, progress, interruption/resume, integrity failure recovery, successful setup, restart/autoload, native load failure/retry, Chat while loading, offline startup with an installed model, and app background/resume.**
- [x] **Step 6: Record actual device/model size, startup responsiveness, and observed memory/resource limitations. Do not claim inference or performance success without a real model and completed device run.**
- [x] **Step 7: Update README/runtime documentation and append a changelog entry only with observed results; run `git diff --check` and inspect the full diff.**

## Follow-On Work (Separate Plans)

After model setup and autoload are verified, create focused plans for the remaining user-requested work rather than extending this change:

1. Conversational UI, activity progress, permission explanation, and result-card improvements, preserving approval and audit policy.
2. Responsive visual polish, accessibility, and motion refinements using existing design tokens and reduced-motion behavior.
3. Reliability/privacy/data ownership and performance audit; implement only evidenced defects or approved user-facing gaps.
4. Final physical-device acceptance across the Realme and tablet when available.

M7 is already complete in the roadmap. These follow-on plans must not reopen or rewrite its historical closeout or invent milestone IDs.
