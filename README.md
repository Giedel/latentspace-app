# LatentSpace

A cross-platform, local-first personal AI assistant built with Flutter.

> **Read this first:** LatentSpace is an early-stage project. This README describes
> both the long-term product vision and the current implementation. Anything marked
> **intended**, **planned**, or **proposed** is a design direction, not a shipped
> feature. See [Current Implementation Status](#current-implementation-status) for
> what the repository actually contains today.

## Product Overview

LatentSpace is a personal AI assistant that helps general users manage different
parts of their everyday lives through one intelligent assistant instead of many
separate applications.

It is built to understand a user's request, organize and retrieve relevant
information, prepare actions, use available tools, and carry out actions the user
approves. The goal is to become one central assistant for everyday life.

LatentSpace is not only an AI agent platform or a chatbot. The agent and tooling
foundation in this repository is the mechanism; the product is a personal assistant
spanning scheduling, notes, everyday research, and personal finance.

## The Problem LatentSpace Aims to Solve

LatentSpace is intended to reduce three kinds of fragmentation:

- **Application fragmentation** — having to use many different applications for
  different everyday needs.
- **Information fragmentation** — personal information being scattered across
  different places.
- **Action fragmentation** — having to manually perform tasks across different
  applications.

## Core Capabilities

The four capability areas below describe the intended product. They are **not**
implemented today except where noted in
[Current Implementation Status](#current-implementation-status).

### A. Personal Scheduling and Reminders

- Manage schedules and upcoming events.
- Create reminders.
- Track tasks and appointments.
- Help users avoid forgetting important responsibilities.
- Assist with everyday planning.

### B. Notes and Information Management

- Capture notes through natural interaction.
- Organize useful information.
- Remember relevant details.
- Retrieve previously recorded information.
- Search past information and conversations.
- Help users find information they may have forgotten.

### C. Internet Research and Daily Assistance

- Search the internet when connectivity is available.
- Answer everyday questions.
- Find recipes and ingredients.
- Prepare grocery lists.
- Provide cooking instructions.
- Assist with everyday planning and decisions.

Internet access is treated separately from AI model selection. LatentSpace is
designed to use local AI models for inference while still being able to use
internet-based tools when online.

### D. Personal Finance Management

- Track available funds.
- Record expenses.
- Manage budgets.
- Observe spending habits.
- Provide spending summaries and insights.
- Help users understand their financial situation.

### Connected, Not Isolated

These four areas are not meant to operate as isolated modules. They are intended to
share relevant information and work together. For example:

- A user asks whether they can afford a new phone. LatentSpace could check their
  recorded funds, budget, and recent spending before answering.
- A user requests a grocery list. LatentSpace could consider their budget, estimate
  costs, prepare the list, and record the actual expense after the user confirms the
  purchase.

These are intended capabilities, not claims that they are already implemented.

## Core Product Principles

### A. Local-first and Offline-capable

- Local AI models are the priority for the initial version.
- The initial version does not depend on cloud AI models for inference.
- Core application functionality should remain useful without internet access.
- User data should remain accessible locally.
- Local AI inference should support offline assistance.
- Internet-dependent services should become unavailable gracefully when offline.
- Users should be able to keep using LatentSpace offline for extended periods,
  including weeks.

### B. Hybrid Data Management (Intended)

The long-term design uses both local and cloud storage:

- Store user data locally.
- Synchronize data with an online service when connectivity is available.
- Support encrypted cloud backup and recovery.
- Keep local data accessible without cloud connectivity.
- Do not make cloud storage necessary for basic application functionality.

Cloud synchronization and backup are intended to be **optional and account-based**.
No cloud provider or backend service is implemented or selected in this repository
today; the current implementation stores data locally only.

### C. Automatic Synchronization (Intended)

Synchronization is intended to happen automatically when connectivity is available.
The intended conflict-handling behavior is:

1. Automatically combine changes when it is safe.
2. Preserve both versions when necessary to prevent data loss.
3. Ask the user to decide when a conflict cannot be safely resolved.
4. Never silently discard important user information.

This is a design goal, not an implemented feature.

### D. User Data Ownership and Control (Intended)

Users should have full ownership and control of their personal data. Intended
capabilities include:

- Accessing their information.
- Viewing and managing stored information.
- Editing and deleting information.
- Exporting their data.
- Managing their cloud backups.
- Restoring their data on another device.

These capabilities are not yet implemented.

### E. Privacy and Security

Personal information must be protected, including notes, financial records,
appointments, conversations, AI memory, and other personal information. The intended
design requires encryption for locally stored data and for data transferred to cloud
services. Specific encryption algorithms and security implementations are not yet
finalized or implemented; do not treat them as shipped.

### F. User Accounts (Intended)

- Basic application use should not require an account.
- Users who want cloud synchronization and backup must use an account.
- Users should be able to restore their backed-up information on a new device.
- The supported device limit per account is undecided.

No account system is implemented today.

### G. User Approval and Control

LatentSpace is designed to prepare actions rather than silently modify important
user information. For example, it can prepare schedules, tasks, expenses, and budgets,
present the proposed changes, and save approved changes.

The implemented agent keeps this rule: AI-proposed actions require the appropriate
user approval and permission checks before they are carried out.

### H. Connected Capabilities

Different capability areas should communicate through shared information and
services. For example, scheduling, notes, research, and finance should be able to work
together when relevant.

### I. Cross-platform

Flutter is the primary application framework. The product vision includes multiple
platforms, but only the currently implemented and verified platform should be treated
as supported. Today the Android target is the implemented one; the other platform
folders are standard Flutter scaffolding and are not verified.

## AI Memory System

Memory is an important part of LatentSpace. The intended behavior is for LatentSpace
to remember almost everything useful from a user's activities and information, such
as user preferences, important personal details, past conversations, tasks and
appointments, spending habits, and notes and saved information.

Users must be able to:

- View what LatentSpace remembers.
- Search their stored information.
- Edit remembered information.
- Delete remembered information.

The AI should be able to retrieve relevant information when answering questions.

### Recommended Memory Architecture (Proposed)

The following layered memory design is a **proposed architectural direction, not an
implemented feature**:

1. **Original Data** — preserve original records such as conversations, notes, tasks,
   appointments, expenses, and attachments.
2. **Organized Data** — extract useful structured information from original records.
3. **Search Indexes** — support keyword search and meaning-based search to retrieve
   relevant information.
4. **Active AI Memory** — maintain useful summaries and important facts that help the
   AI respond efficiently.

Important principles:

- Original records remain the source of truth.
- AI-generated summaries must not replace original information.
- Search should support both exact terms and meaning-based queries.
- Memory should help the AI retrieve information without loading the entire database
  into every request.
- Users must remain in control of their stored information.

Semantic search, embeddings, and this layered architecture are **not implemented**.
The current database schema is agent-centric and does not yet include the memory
tables described in the architecture documents.

## Connected Information and Answer Transparency

LatentSpace is intended to use relevant information from different capability areas
together. For example, a financial question may require information from recorded
expenses, available funds, and budgets.

The assistant should also explain the sources behind important answers, for example:

> "You have ₱15,000 available based on your recorded expenses and budget."

The goal is to help users understand where answers come from and identify incorrect
information. This is intended product behavior, not necessarily an existing feature.

## User Interaction Roadmap

The intended development order is:

1. Build the application's main interfaces and navigation structure.
2. Implement text-based chat with attachment support.
3. Implement voice conversations.
4. Implement voice commands.

These are planned stages unless the repository proves otherwise. Today the project has
a responsive application shell (phone bottom navigation and tablet navigation rail), a
Home dashboard, a Settings screen with theme and text-size preferences, a text-based
agent task screen, and a task history view. Full conversational chat, attachment
support, voice conversations, and voice commands are **not implemented**.

## Current Implementation Status

This section reflects the actual repository state, not the full product vision. The
project is currently an **agent and tooling foundation**, not the complete personal
assistant.

> The current development phase is **Phase C3 (user approval interface)**, implemented
> on `main`. Phases A, B, C1, C2, and C3 are merged into `main`.

### Implemented

- **Responsive application shell:** phone layout with bottom navigation (Home, History,
  Settings) and a center Assistant action; tablet layout with a `NavigationRail`. Home
  and Settings are embedded tabs, while History and the Assistant action open the
  existing full-screen pages as routes. Material 3 light and dark theming.
- **Home dashboard:** greeting, Start Agent Task action, local AI runtime shortcut, and
  a recent finished-tasks list built from existing agent task data.
- **Settings:** System, Light, and Dark theme selection; a persistent text-size
  preference applied on top of platform (including non-linear) text scaling; and
  shortcuts to task history and the AI runtime test screen.
- On-device inference bridge: `InferenceEngine` contract and `LiteRtEngine` over
  Android platform channels.
- Android native LiteRT-LM handler with streaming tokens, cancellation, and resource
  cleanup.
- Android Storage Access Framework (SAF) **model importer** and Dart model-file
  manager. (This is model import only; it is not the workspace filesystem backend.)
- Temporary AI Runtime Test screen for importing, loading, and prompting a local
  `.litertlm` model.
- **Phase A database foundation:** Drift/SQLite with an agent-centric schema, DAOs,
  repositories, Riverpod dependency injection, and a `RecoveryService` skeleton. The
  recovery service is implemented but not yet invoked from app startup.
- **Phase B filesystem tools:** sandboxed `SandboxFileSystem` contract,
  temporary-directory backend, path-traversal and symlink safety, and five tools
  (`read_file`, `create_file`, `edit_file`, `organize_files`, `search_files`) with
  argument validation, risk-based permissions, snapshots, and rollback.
- **Phase C1 agent loop:** `AgentRunner`, prompt builder, response parser,
  understanding approval with correction/cancellation, bounded execution, a single
  active task, and persistence of task, event, and tool-call records.
- **Phase C2 task-scoped tool permissions:** model-proposed `allowed_tools`, explicit
  user-granted tool scope, per-task approval caching, and mandatory per-call approval
  for `sensitive` and `external` tools.
- **Phase C3 user approval interface:** agent task screen with request input,
  understanding review card, blocking tool-permission dialog, live progress timeline,
  and cancel control; finished-task history list and detail views; and an idempotent
  app-private **development workspace** bootstrap (temporary-directory backend, no
  Android SAF).

### Planned / Not Yet Started

- Personal scheduling and reminders interface and domain tables.
- Notes and information management.
- Personal finance management.
- Full conversational chat interface with attachment support. (A basic text-based
  agent task screen exists; this is not the full chat experience.)
- Voice conversations and voice commands.
- Android SAF workspace backend and workspace permission-review UI.
- Background/foreground-service execution and startup invocation of `RecoveryService`.
- The full 11-table domain schema described in the architecture documents. The current
  implemented schema is an 8-table agent-centric foundation.
- AI memory system (`user_context_memory`, `memory_embeddings`) and semantic search.
- Cloud synchronization, encrypted cloud backup/recovery, account management, and
  cross-device synchronization.
- Encryption of all personal data (local database encryption is a design goal).
- Final-result validation and atomic multi-record domain commits (long-term target).

### Explicitly Not Implemented

The following must **not** be assumed from this repository: complete personal
scheduling, notes management, personal finance management, chat interface, attachment
support, voice conversations, voice commands, cloud synchronization, cloud backup and
recovery, account management, cross-device synchronization, encryption of all personal
data, a complete AI memory system, and semantic search.

## Technology Stack

- **Framework:** Flutter 3.50.1 (stable channel)
- **Language:** Dart 3.14.0
- **App version:** `1.2.0+19` (see `pubspec.yaml`)
- **Primary target:** Android (`com.example.latentspace`, Java 17, SDK 36 toolchain,
  minSdk from the Flutter default, currently 24). Other Flutter platform folders are
  present but not verified.
- **State management:** Riverpod (`flutter_riverpod` ^3.5.0)
- **UI system:** Material 3 (`material_ui` ^1.1.0)
- **On-device inference:** LiteRT-LM over Android platform channels, targeting Google
  Gemma models (the AI runtime design targets Gemma 4 E2B IT).
- **Persistence:** Drift (`drift` ^2.35.x) with `sqlite3` ^3.x native bindings,
  `path_provider`, `path`, and `uuid`.
- **Development:** `flutter_lints`, `drift_dev`, `build_runner`.

No cloud provider, backend service, or account system is implemented or selected.

## Architecture and Project Structure

The application follows a layered, feature-based architecture with unidirectional
data flow:

- **UI** (`features/`) watches Riverpod state and dispatches user events.
- **State** (Riverpod providers/notifiers) coordinates application behavior.
- **Repositories** (`core/database/repositories/`) provide domain operations.
- **DAOs and Drift tables** (`core/database/daos/`, `core/database/tables/`) handle
  local persistence.
- **Agent and tools** (`core/ai/agent/`) run the inference/tool loop. The
  `ToolExecutor` always validates, authorizes, then executes; tools depend on the
  `SandboxFileSystem` contract rather than a concrete backend.
- **Inference** (`core/ai/runtime/`) is accessed through the `InferenceEngine`
  interface; the only concrete engine is `LiteRtEngine` over Android platform channels.

```text
latentspace/
├── lib/
│   ├── main.dart                              # Bootstrap: database, preferences,
│   │                                          #   ProviderScope overrides
│   ├── app.dart                               # MaterialApp, theme, text scaling, shell
│   │
│   ├── core/
│   │   ├── ai/
│   │   │   ├── agent/                         # AgentRunner, prompt builder,
│   │   │   │   │                              #   response parser, models, status
│   │   │   │   └── tools/                     # Tool contract, validation, registry,
│   │   │   │       └── filesystem/            #   permissions, executor, filesystem tools
│   │   │   └── runtime/                       # InferenceEngine + model management
│   │   │       ├── interfaces/inference_engine.dart
│   │   │       ├── engines/litert/litert_engine.dart
│   │   │       └── model_manager/
│   │   ├── constants/                         # App constants, strings, preference keys,
│   │   │                                      #   text-scale limits
│   │   ├── database/                          # Drift database, migrations, pragmas
│   │   │   ├── app_database.dart
│   │   │   ├── database_providers.dart
│   │   │   ├── daos/                          # Workspace, task, event, tool call,
│   │   │   │                                  #   snapshot, model, settings
│   │   │   ├── tables/                        # Agent-centric Drift table definitions
│   │   │   └── repositories/                  # Workspace, task, event, model, settings
│   │   ├── filesystem/                        # Sandbox contract, temp backend,
│   │   │   │                                  #   path safety, snapshots, rollback
│   │   ├── preferences/app_preferences.dart   # Startup preference loading
│   │   ├── services/                          # RecoveryService, agent workspace
│   │   │   │                                  #   bootstrap, service DI
│   │   └── theme/
│   │       ├── app_theme.dart                 # Material 3 light/dark theme
│   │       ├── app_tokens.dart                # Spacing, size, radius, breakpoint tokens
│   │       └── multiplier_text_scaler.dart    # User text scale over platform scaling
│   │
│   ├── features/
│   │   ├── home/pages/home_page.dart          # Home dashboard
│   │   ├── shell/                             # Responsive shell, navigation bar/rail,
│   │   │                                      #   center assistant action
│   │   ├── settings/                          # Settings page and theme/text-size
│   │   │                                      #   controllers
│   │   ├── agent/                             # C3 approval UI: task session,
│   │   │   │                                  #   review card, permission dialog,
│   │   │   │                                  #   progress timeline, cancel
│   │   ├── history/                           # Finished-task list and detail views
│   │   └── testing/                           # AI runtime test screen
│   │
│   └── shared/                                # Shared status/risk/approval helpers
│       └── widgets/                           # SectionHeader, EmptyState, StatusChip
│
├── android/app/src/main/kotlin/com/example/latentspace/
│   ├── MainActivity.kt                        # Registers platform channels
│   ├── InferenceChannelHandler.kt             # LiteRT-LM load / generate / cancel / close
│   └── ModelImportChannelHandler.kt           # SAF picker + streamed model copy
│
├── test/                                      # Unit, widget, database, filesystem,
│                                              #   agent, and UI tests
├── docs/architecture/                         # Architecture specifications
├── pubspec.yaml
├── analysis_options.yaml
├── CHANGELOG.md
└── README.md
```

### Native Channels (Android)

| Channel | Type | Purpose |
| :--- | :--- | :--- |
| `com.latentspace/inference` | MethodChannel | `getDefaultModelDir`, `loadModel`, `generate`, `cancel`, `closeEngine` |
| `com.latentspace/token_stream` | EventChannel | Streamed token chunks; closes on the `endOfStream` sentinel |
| `com.latentspace/model_import` | MethodChannel | `pickAndImportModel`, `listImportedModels`, `deleteModel` |
| `com.latentspace/import_progress` | EventChannel | Import progress events (`status`, `progress`, `message`) |

Models are stored in the app-private directory `files/models/litert/` and are never
committed to Git.

### Database Foundation Notes

- The **implemented** schema is an agent-centric Drift/SQLite database with 8 tables:
  `workspaces`, `agent_tasks`, `agent_events`, `agent_tool_calls`, `task_artifacts`,
  `file_snapshots`, `local_models`, and `app_settings`.
- Schema version `3`, with foreign keys enabled, WAL journal mode,
  `synchronous = NORMAL`, and `busy_timeout = 5000`.
- The **11-table domain schema** in the architecture documents (finance ledger, admin
  tasks, schedule events, reminders, validation staging, memory, and so on) is a
  proposed design and is **not** implemented.
- After changing Drift tables or DAOs, regenerate code:

```bash
dart run build_runner build
```

### Filesystem Tools Notes

- Paths are workspace-relative only. Absolute paths, `..` traversal, backslashes, and
  null bytes are rejected; symlinks are never followed outside the workspace.
- `read_file` and `search_files` are classified safe; `create_file`, `edit_file`, and
  `organize_files` are classified destructive.
- The `ToolExecutor` validates arguments against each tool schema, then applies the
  permission policy: safe tools run automatically, destructive tools require an
  explicit approval decision, and an explicit denial always blocks.
- Files are snapshotted before overwrite, edit, move, rename, or delete, and can be
  restored deterministically (newest first). Rollback restores captured content but
  does not remove newly created files or directories.
- Only the temporary-directory backend exists today; an Android SAF workspace backend
  is not implemented.

## Detailed Architecture Documentation

Detailed technical specifications live in `docs/architecture/`:

- [`docs/architecture/APPLICATION_ARCHITECTURE.md`](docs/architecture/APPLICATION_ARCHITECTURE.md)
- [`docs/architecture/AI_RUNTIME_DESIGN.md`](docs/architecture/AI_RUNTIME_DESIGN.md)
- [`docs/architecture/DATABASE_DESIGN.md`](docs/architecture/DATABASE_DESIGN.md)
- [`docs/architecture/PHASE_A_FOUNDATION.md`](docs/architecture/PHASE_A_FOUNDATION.md)
- [`docs/architecture/PHASE_B_FILESYSTEM_TOOLS.md`](docs/architecture/PHASE_B_FILESYSTEM_TOOLS.md)

These documents include both implemented work and approved/proposed designs; where a
document describes a future design, treat it as a specification rather than a claim of
shipped functionality.

## Installation and Development

### Prerequisites

Ensure Flutter and the Android SDK are installed and configured:

```bash
flutter doctor
```

### Get Dependencies

```bash
flutter pub get
```

### Static Analysis

```bash
flutter analyze
```

### Build for Android (Debug APK)

```bash
flutter build apk --debug
```

The compiled APK is written to `build/app/outputs/flutter-apk/app-debug.apk`.

## Testing

Run the full test suite with:

```bash
flutter test
```

Tests cover unit, widget, database, repository, migration, filesystem, snapshot, tool,
agent-loop, and UI behavior under `test/`. Only report a test run as passing when its
actual output was observed.

## Semantic Versioning

LatentSpace follows **Semantic Versioning** (`MAJOR.MINOR.PATCH`):

- **Major release:** Increment `MAJOR` by 1 and reset `MINOR` and `PATCH` to `0`
  (e.g., `1.0.0` → `2.0.0`).
- **New feature release:** Increment `MINOR` by 1 and reset `PATCH` to `0`
  (e.g., `1.0.0` → `1.1.0`).
- **Bug-fix release:** Increment `PATCH` by 1 (e.g., `1.0.0` → `1.0.1`).

Versioning guidelines:

- Keep the app version in `pubspec.yaml` consistent with the last release version and
  preserve build-number management (`+N`).
- Do not increment the release version for every commit; documentation-only changes,
  internal refactoring, and routine maintenance do not require a version bump.
- Use Git tags for actual releases in `vMAJOR.MINOR.PATCH` format (e.g., `v1.0.0`)
  only when the corresponding version is ready for release.

### Development Versions

Development changes tracked in `CHANGELOG.md` use
`MAJOR.MINOR.PATCH-dev.NUMBER` (e.g., `1.3.0-dev.1`). The project lead assigns a unique,
sequential development version to each meaningful change; numbers are never reused, and
multiple changes on the same date receive different numbers. Development changelog
versions do not require a `pubspec.yaml` bump. Actual releases use plain
`MAJOR.MINOR.PATCH` without the development suffix. See root `AGENTS.md` for the full
versioning rules.

## Git Contribution Workflow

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

For substantial work, use a feature branch and open a pull request rather than pushing
directly to `main`.

Root `AGENTS.md` defines shared team ownership and the pull-request changelog workflow.
In short, every meaningful pull request includes a `Proposed Changelog Entry` section
with what changed, why, affected areas, and test results. Contributors must not edit the
main `CHANGELOG.md`, assign official development versions, or rewrite existing entries.
The project lead assigns the next development version and adds the approved entry before
merging.
