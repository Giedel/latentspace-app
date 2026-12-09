# LatentSpace

On-device AI Agent Platform built with Flutter.

## Overview

LatentSpace is an on-device AI Agent application designed to provide privacy-first, local intelligence workflows with clean, modular architecture.

## Tech Stack & Environment

- **Framework:** Flutter 3.50.1 (Channel stable)
- **Language:** Dart 3.14.0
- **Primary Target:** Android (API 36 / Android SDK 36.0.0, Java 17)
- **State Management:** Riverpod (`flutter_riverpod` ^3.5.0)
- **UI System:** Material 3 (`material_ui` ^1.1.0)

## Dependencies

- `flutter_riverpod`: ^3.5.0 (State management and dependency injection)
- `material_ui`: ^1.1.0 (Material Design UI components)
- `drift` / `drift_dev`: local SQLite ORM and code generator
- `sqlite3`: native SQLite bindings (3.x, native-assets based)
- `path_provider` / `path`: database file location
- `uuid`: stable identifiers for tasks, events, and workspaces
- `flutter_lints`: ^6.0.0 (Recommended static analysis rules)
- `build_runner`: Drift code generation (development only)

## Current Implementation Status

This repository is currently at **Phase C3** (user approval interface). The development order is:

**Merged into `main`:**
- **Phase A:** Database foundation (Drift/SQLite with agent-centric schema, DAOs, repositories, Riverpod DI, recovery service skeleton).
- **Phase B:** Filesystem tools layer (sandboxed tool contract, temporary-directory backend, five tools with argument validation, risk-based permissions, snapshots, and rollback).
- **Phase C1:** Agent loop (`AgentRunner`, prompt builder, response parser, understanding approval with correction/cancellation, bounded execution, single active task, persistence of task/event/tool-call records).
- **Phase C2:** Task-scoped tool permissions (`allowed_tools`, explicit user-granted tool scope, per-task approval caching, mandatory per-call approval for `sensitive` and `external` tools).
- **Phase C3:** User approval interface (agent task screen with request input, understanding review card, blocking tool-permission dialog, live progress timeline, cancel control; finished-task history list and detail views; app-private development workspace bootstrap).

**Not yet merged / not started:**
- Phase C4 and later development phases have not yet been approved.
- Personal scheduling and reminders interface and domain tables.
- Notes and information management.
- Personal finance management.
- Full conversational chat interface with attachment support (a basic text-based agent task screen exists; this is not the full chat experience).
- Voice conversations and voice commands.
- Android SAF workspace backend and workspace permission-review UI.
- Background/foreground-service execution and startup invocation of `RecoveryService`.
- The full 11-table domain schema described in the architecture documents. The current implemented schema is an 8-table agent-centric foundation.
- AI memory system (`user_context_memory`, `memory_embeddings`) and semantic search.
- Cloud synchronization, encrypted cloud backup/recovery, account management, and cross-device synchronization.
- Encryption of all personal data (local database encryption is a design goal).
- Final-result validation and atomic multi-record domain commits (long-term target).

Implemented:

- Flutter application shell, Material 3 light/dark theme, and home screen.
- Local inference bridge: `InferenceEngine` contract and `LiteRtEngine` over Android platform channels.
- Android native LiteRT-LM handler with streaming tokens, cancellation, and resource cleanup.
- Android Storage Access Framework (SAF) model importer and Dart model-file manager.
- Temporary AI Runtime Test screen for importing, loading, and prompting a local `.litertlm` model.
- Unit, widget, platform-channel, database, repository, recovery, filesystem, snapshot, and tool tests.

Planned (not yet implemented):

- Android SAF workspace backend and permission-review UI.
- Chat interface with real-time agent activity, History, and Settings UI.
- Final-result validation and Android foreground-service background execution.

## Project Structure

```text
latentspace/
├── lib/
│   ├── main.dart                              # Bootstrap & ProviderScope
│   ├── app.dart                               # MaterialApp, theme, home route
│   │
│   ├── core/
│   │   ├── ai/
│   │   │   ├── agent/
│   │   │   │   ├── agent_status.dart          # Task/event/risk/approval constants
│   │   │   │   └── tools/                     # Tool contract, validation, registry,
│   │   │   │       └── filesystem/            # permissions, executor, filesystem tools
│   │   │   └── runtime/                       # Inference engine + model management
│   │   │       ├── interfaces/inference_engine.dart
│   │   │       ├── engines/litert/litert_engine.dart
│   │   │       └── model_manager/
│   │   │           ├── model_descriptor.dart
│   │   │           └── model_file_manager.dart
│   │   ├── database/
│   │   │   ├── app_database.dart              # Drift database, migrations, pragmas
│   │   │   ├── database_providers.dart        # Riverpod DI for DB/DAOs/repositories
│   │   │   ├── daos/                          # Workspace, task, event, tool call, snapshot, model, settings
│   │   │   ├── tables/                        # Agent-centric Drift table definitions
│   │   │   └── repositories/                  # Workspace, task, event, model, settings
│   │   ├── filesystem/
│   │   │   ├── sandbox_file_system.dart       # Backend-independent workspace contract
│   │   │   ├── temp_directory_file_system.dart# Development/test backend
│   │   │   ├── workspace_path.dart            # Path normalization + traversal guard
│   │   │   ├── snapshot_storage.dart          # Snapshot byte storage
│   │   │   └── file_snapshot_service.dart     # Capture + rollback
│   │   ├── services/
│   │   │   ├── recovery_service.dart          # Interrupted-task recovery skeleton
│   │   │   └── service_providers.dart         # Riverpod DI for services
│   │   ├── constants/app_constants.dart       # App-wide constants
│   │   └── theme/app_theme.dart               # Material 3 light & dark themes
│   │
│   └── features/
│       ├── home/pages/home_page.dart          # Landing screen
│       └── testing/
│           ├── controllers/ai_runtime_test_controller.dart
│           ├── models/ai_runtime_test_state.dart
│           ├── pages/ai_runtime_test_page.dart
│           └── widgets/status_chip.dart
│
├── android/app/src/main/kotlin/com/example/latentspace/
│   ├── MainActivity.kt                        # Registers platform channels
│   ├── InferenceChannelHandler.kt             # LiteRT-LM load / generate / cancel / close
│   └── ModelImportChannelHandler.kt           # SAF picker + streamed copy into app storage
│
├── test/
│   ├── helpers/
│   │   ├── test_database.dart                 # In-memory database factory
│   │   └── filesystem_tool_test_context.dart  # Temp workspace + DB + snapshots
│   ├── widget_test.dart
│   ├── core/ai/runtime/litert_engine_test.dart
│   ├── core/ai/agent/tools/                   # Argument, permission, executor, filesystem tool tests
│   ├── core/database/                         # Workspace, settings, task, event, provider tests
│   ├── core/filesystem/                       # Path, temp backend, snapshot tests
│   ├── core/services/recovery_service_test.dart
│   └── features/testing/
│       ├── ai_runtime_test_deduplication_test.dart
│       └── ai_runtime_test_screen_test.dart
│
├── docs/architecture/                         # Architecture specifications
│   ├── APPLICATION_ARCHITECTURE.md
│   ├── AI_RUNTIME_DESIGN.md
│   ├── DATABASE_DESIGN.md
│   ├── PHASE_A_FOUNDATION.md                  # Implemented Phase A foundation notes
│   └── PHASE_B_FILESYSTEM_TOOLS.md            # Implemented Phase B tool layer notes
├── pubspec.yaml
├── analysis_options.yaml
├── CHANGELOG.md
└── README.md
```

### Database Foundation (Phase A)

Phase A adds an additive Drift database; it does not change the existing model import or inference flow.

- **Tables:** `workspaces`, `agent_tasks`, `agent_events`, `agent_tool_calls`, `task_artifacts`, `file_snapshots`, `local_models`, `app_settings`.
- **Integrity:** foreign keys enabled, WAL journal mode, `synchronous = NORMAL`, `busy_timeout = 5000`; schema version `3` with explicit migration hooks. Phase B added `file_snapshots.kind` (v2) for file, directory, and symlink snapshots, and `file_snapshots.creation_order` (v3) assigned by SQLite on insert for permanent creation-order rollback.
- **Relationships:** deleting a task cascades to its events, tool calls, artifacts, and snapshots. Removing a workspace sets `agent_tasks.workspace_id` to null and keeps the stored `workspace_label` so History survives workspace removal.
- **Recovery:** `RecoveryService` marks orphaned active tasks as `interrupted` and logs a real `TASK_INTERRUPTED` event. It is ready but not yet invoked from app startup.
- **Code generation:** after changing Drift tables or DAOs, run:

```bash
dart run build_runner build
```

### Filesystem Tools (Phase B)

Phase B adds a sandboxed tool layer above the filesystem abstraction. It does not use Android SAF yet; the temporary-directory backend exists for development and tests. A SAF backend can implement the same contract later.

- **Boundary rules:** paths are workspace-relative only. Absolute paths, `..` traversal, backslashes, and null bytes are rejected. Symlinks are never followed outside the workspace: reads reject broken or escaping links, mutations refuse to write through a link at all, and the backend can inspect, move, and delete links without ever touching their targets. At the tool layer, `create_file`, `edit_file`, and `organize_files` (`move`, `rename`, `copy`) reject symbolic-link paths as source or destination; only `organize_files` `delete` removes a link itself.
- **Tools:** `read_file` and `search_files` are safe; `create_file`, `edit_file`, and `organize_files` modify the workspace and are classified destructive.
- **Permissions:** `ToolExecutor` validates arguments against each tool schema, then applies `ToolPermissionPolicy`. Safe tools run automatically; destructive tools require an explicit `approved` decision, and an explicit denial always blocks.
- **Snapshots:** files are captured before overwrite, edit, move, rename, or delete; destructive tools refuse symbolic-link paths before capturing so a rejected call leaves no snapshot behind. `FileSnapshotService` stores original bytes outside the workspace, records an unsigned FNV-1a checksum in `file_snapshots`, and can restore one snapshot or an entire task (newest first, ordered deterministically by `createdAt` then `creation_order`), clearing conflicting links (and removing a directory when restoring a symlink over it without following links inside) and recreating parent directories as needed. Rollback only restores previously captured content and does not remove newly created files or directories (for example, rolling back a move restores the source while leaving the moved destination copy).
- **Limits:** reads default to 100 KB (5 MB hard cap), edits are capped at 5 MB, search content defaults to 200 KB per file, and snapshots are capped at 5 MB.
- **Not included:** terminal/shell tools, the native SAF channel, the permission-review UI, and agent-loop integration.

```dart
final registry = createFilesystemToolRegistry();
final executor = ToolExecutor(registry: registry);
```

### Native Channels (Android)

| Channel | Type | Purpose |
| :--- | :--- | :--- |
| `com.latentspace/inference` | MethodChannel | `getDefaultModelDir`, `loadModel`, `generate`, `cancel`, `closeEngine` |
| `com.latentspace/token_stream` | EventChannel | Streamed token chunks; closes on the `endOfStream` sentinel |
| `com.latentspace/model_import` | MethodChannel | `pickAndImportModel`, `listImportedModels`, `deleteModel` |
| `com.latentspace/import_progress` | EventChannel | Import progress events (`status`, `progress`, `message`) |

Models are stored in the app-private directory `files/models/litert/` and are never committed to Git.

## Running the Application

### Prerequisites

Ensure Flutter and Android SDK environment variables are loaded:

```bash
flutter doctor
```

### Getting Dependencies

```bash
flutter pub get
```

### Running Static Analysis

```bash
flutter analyze
```

### Running Unit & Widget Tests

```bash
flutter test
```

### Building for Android

To build the debug APK:

```bash
flutter build apk --debug
```

The compiled APK will be located at:
`build/app/outputs/flutter-apk/app-debug.apk`

## Semantic Versioning

LatentSpace follows **Semantic Versioning** (`MAJOR.MINOR.PATCH`):

- **Major release:** Increment `MAJOR` by 1 and reset `MINOR` and `PATCH` to `0` (e.g., `1.0.0` → `2.0.0`).
- **New feature release:** Increment `MINOR` by 1 and reset `PATCH` to `0` (e.g., `1.0.0` → `1.1.0`).
- **Bug-fix release:** Increment `PATCH` by 1 (e.g., `1.0.0` → `1.0.1`).

Versioning guidelines:
- Keep the app version in `pubspec.yaml` consistent with the release version and preserve build-number management (`+N`).
- Do not increment the release version for every commit; documentation-only changes, internal refactoring, and routine maintenance do not require a version bump.
- Use Git tags for actual releases in `vMAJOR.MINOR.PATCH` format (e.g., `v1.0.0`) only when the corresponding version is ready for release.

## Git Workflow

1. Make changes.
2. Run `flutter analyze`.
3. Run `flutter test`.
4. Review the changes (`git status` / `git diff`).
5. Commit with a clear message using standard prefixes:
   - `feat:` New feature
   - `fix:` Bug fix
   - `docs:` Documentation changes
   - `refactor:` Internal code restructuring
   - `test:` Test changes
   - `chore:` Maintenance and project setup
6. Push to GitHub (`git push`).
