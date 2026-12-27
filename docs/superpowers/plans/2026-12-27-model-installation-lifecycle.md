# Model Installation & Lifecycle Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** Automatically install, verify, load, and maintain the single required Gemma 4 E2B IT model while keeping Chat and Agent unavailable until inference is ready.

**Architecture:** A Riverpod-owned `ModelLifecycleManager` coordinates one Android WorkManager download service, verifies the artifact in Dart, and requests loading through the existing `InferenceCoordinator`. WorkManager writes a resumable temporary file under app-private internal storage; only a verified file is atomically promoted to the canonical model path.

**Tech Stack:** Flutter/Dart, Riverpod, Kotlin, AndroidX WorkManager 2.12.0, existing LiteRT-LM inference channel, Dart `crypto` and `path_provider` dependencies.

**Spec:** User request, “Milestone: Model Installation & Lifecycle” (2026-12-27).

## Global Constraints

- Model is fixed to `gemma-4-E2B-it.litertlm` from `litert-community/gemma-4-E2B-it-litert-lm`.
- Pin repository revision `ee5aff3ceb300961612fa38b314dd4ff8dfabea0`.
- Expected size is 2,481,831,936 bytes; expected SHA-256 is `3bbd6af6e175fec302cf1a0ebbbf13a0dd15a446215e20abec980042d9f27415`.
- Use app-private internal storage; no external storage permissions, SAF, picker, import, selector, pause, or cancellation UI.
- Preserve `InferenceCoordinator`, `InferenceEngine`, `LiteRtEngine`, native inference channels, streaming, and cancellation.
- Do not run full Flutter tests, Android builds, emulator tests, physical-device checks, or inference benchmarks.
- Report Android scheduler limits; never claim the OS guarantees uninterrupted execution.

## Files and Responsibilities

- Add fixed artifact metadata and lifecycle state/model types under `lib/core/ai/runtime/model_lifecycle/`.
- Add a Dart lifecycle manager, integrity verifier, and platform download service under that directory.
- Add one Android WorkManager worker and model-download method/event channel; remove the obsolete importer handler and channel.
- Add a first-launch installation page and root startup gate; update Chat/Agent inference guard in `InferenceCoordinator`.
- Remove only the importer-specific `ModelFileManager` and `ModelDescriptor` if no remaining consumer exists; preserve model registry/database infrastructure unless migration review proves it is importer-only.
- Add focused lifecycle, integrity, provider, UI, and readiness tests; update architecture docs, roadmap, and changelog without changing app version.

## Tasks

### 1. Artifact and lifecycle contracts

- [x] Add immutable model metadata and lifecycle states, including all required failure states.
- [x] Add pure tests for fixed metadata, state transitions, and user-facing status mapping.
- [x] Check Android `minSdk` compatibility with stable WorkManager 2.12.0 and its documented API floor.

### 2. Durable background download and private storage

- [x] Add a unique WorkManager request with foreground notification, network constraint, and persisted work identity; expose no cancellation or pause operation.
- [x] Stream to `filesDir/models/<artifact>.part`, persist actual byte progress, validate HTTP status/range responses, resume when supported, and restart safely otherwise.
- [x] Check available internal storage before enqueue and report low storage without touching a valid installed model.
- [x] Observe existing work after process restart and avoid duplicate requests; report actual queued/running/succeeded/failed state.
- [ ] Add direct Android WorkManager worker tests for unique work, range resume/restart, and storage/network failures; this repository has no existing native worker test harness. The Dart manager and lifecycle suites cover persisted status consumption, duplicate initialization, retry, verification, and readiness.

### 3. Verification and installation

- [x] Stream SHA-256 verification and exact-size checks over the completed temporary artifact.
- [x] Atomically rename the verified temporary artifact to the fixed final path; reject/remove only incomplete or corrupt temporary data.
- [x] Keep a valid existing model untouched on download or verification failure.
- [x] Add tests for size mismatch, hash mismatch, interrupted temp files, and safe replacement behavior.

### 4. Lifecycle orchestration and inference readiness

- [x] Add one Riverpod lifecycle owner that reconciles installation, durable work, verification, loading, readiness, and retry.
- [x] Load only through the app-scoped `InferenceCoordinator`; expose a coordinator readiness guard so no Chat or Agent path reaches inference before successful loading.
- [x] Recover completed downloads after process restart and silently load an already-installed valid model on later launches.
- [x] Add tests for first install, already-installed startup, duplicate start, recovery, retries, load failure, and blocked inference.

### 5. Startup UI and importer removal

- [x] Add a first-launch full-screen install experience with actual progress/status, no pause/cancel/import controls, and a retry path for recoverable download failures.
- [x] Keep the normal application visible during later-launch loading while guarding inference and presenting a clear loading failure/retry state.
- [x] Remove all importer-specific Dart/native channels, calls, tests, and documentation after repository-wide reference checks.
- [x] Preserve native inference and all shared inference components.

### 6. Documentation and focused verification

- [x] Document artifact provenance/license, Android background behavior and limits, storage location, lifecycle/readiness, and failure recovery.
- [x] Update roadmap and append a changelog entry using established format; do not alter historical entries or app version.
- [x] Run targeted tests, changed-Dart formatting, `flutter analyze`, permitted Kotlin compilation checks, and `git diff --check`.
- [x] Review the complete diff, branch, base commit, and working-tree status.

## Review Focus

- A partial download or checksum failure must never become loadable and must never replace a valid model.
- Reconnecting after process death must use the existing work and durable progress, not enqueue a second file transfer.
- A user force-stop, OS policy, low storage, or lost network may delay or stop background work; the UI must reflect actual state.
- `InferenceCoordinator` remains the only runtime/model-loading owner.
- The milestone is not currently present as a task in `PROJECT_MILESTONES.md`; reconcile its placement without inventing an unapproved task ID.
