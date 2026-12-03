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

The repository contains the Flutter shell, the local inference prototype, and the Phase A database foundation. It does **not** yet contain the agent loop, tools, chat, history, settings, or background-execution features described in `docs/architecture/`.

Implemented:

- Flutter application shell, Material 3 light/dark theme, and home screen.
- Local inference bridge: `InferenceEngine` contract and `LiteRtEngine` over Android platform channels.
- Android native LiteRT-LM handler with streaming tokens, cancellation, and resource cleanup.
- Android Storage Access Framework (SAF) model importer and Dart model-file manager.
- Temporary AI Runtime Test screen for importing, loading, and prompting a local `.litertlm` model.
- **Phase A foundation:** Drift/SQLite database with an agent-centric schema, DAOs, repositories, Riverpod dependency injection, and an interrupted-task recovery service skeleton.
- Unit, widget, platform-channel, database, repository, recovery, and provider tests.

Planned (not yet implemented):

- General-purpose agent engine and modular tool system (filesystem tools first).
- Risk-based permission enforcement and file snapshots/rollback.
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
│   │   │   ├── agent/agent_status.dart        # Task/event/risk/approval constants
│   │   │   └── runtime/                       # Inference engine + model management
│   │   │       ├── interfaces/inference_engine.dart
│   │   │       ├── engines/litert/litert_engine.dart
│   │   │       └── model_manager/
│   │   │           ├── model_descriptor.dart
│   │   │           └── model_file_manager.dart
│   │   ├── database/
│   │   │   ├── app_database.dart              # Drift database, migrations, pragmas
│   │   │   ├── database_providers.dart        # Riverpod DI for DB/DAOs/repositories
│   │   │   ├── daos/                          # Workspace, task, event, tool call, model, settings
│   │   │   ├── tables/                        # Agent-centric Drift table definitions
│   │   │   └── repositories/                  # Workspace, task, event, model, settings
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
│   ├── helpers/test_database.dart             # In-memory database factory
│   ├── widget_test.dart
│   ├── core/ai/runtime/litert_engine_test.dart
│   ├── core/database/                         # Workspace, settings, task, event, provider tests
│   ├── core/services/recovery_service_test.dart
│   └── features/testing/
│       ├── ai_runtime_test_deduplication_test.dart
│       └── ai_runtime_test_screen_test.dart
│
├── docs/architecture/                         # Architecture specifications
│   ├── APPLICATION_ARCHITECTURE.md
│   ├── AI_RUNTIME_DESIGN.md
│   ├── DATABASE_DESIGN.md
│   └── PHASE_A_FOUNDATION.md                  # Implemented Phase A foundation notes
├── pubspec.yaml
├── analysis_options.yaml
├── CHANGELOG.md
└── README.md
```

### Database Foundation (Phase A)

Phase A adds an additive Drift database; it does not change the existing model import or inference flow.

- **Tables:** `workspaces`, `agent_tasks`, `agent_events`, `agent_tool_calls`, `task_artifacts`, `file_snapshots`, `local_models`, `app_settings`.
- **Integrity:** foreign keys enabled, WAL journal mode, `synchronous = NORMAL`, `busy_timeout = 5000`; schema version `1` with an explicit migration hook.
- **Relationships:** deleting a task cascades to its events, tool calls, artifacts, and snapshots. Removing a workspace sets `agent_tasks.workspace_id` to null and keeps the stored `workspace_label` so History survives workspace removal.
- **Recovery:** `RecoveryService` marks orphaned active tasks as `interrupted` and logs a real `TASK_INTERRUPTED` event. It is ready but not yet invoked from app startup.
- **Code generation:** after changing Drift tables or DAOs, run:

```bash
dart run build_runner build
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
