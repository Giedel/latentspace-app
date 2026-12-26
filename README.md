# LatentSpace

A general-purpose, local-first personal AI assistant built with Flutter.

> **Read this first:** LatentSpace is an early-stage project. This README describes
> both the long-term product vision and the current implementation. Anything marked
> **intended**, **planned**, or **proposed** is a design direction, not a shipped
> feature. See [Current Implementation Status](#current-implementation-status) for
> what the repository actually contains today.

## Product Overview

LatentSpace is a general-purpose, local-first personal AI assistant that helps people
manage different parts of everyday life through one intelligent assistant instead of
many separate applications.

It is built to understand a user's request, organize and retrieve relevant
information, prepare actions, use available tools, and carry out actions the user
approves. The goal is to become one central assistant for everyday life.

LatentSpace is **not**:

- Just a chatbot.
- Just an AI agent platform.
- A coding-agent application.

The agent and tools are **internal mechanisms** that let the assistant perform tasks.
The product itself is a personal assistant for everyday life, not a developer tool. Its
capability areas are scheduling and reminders, notes and information management,
internet research and daily assistance, and personal finance management. These areas
are intended to share relevant information and work together rather than operate as
isolated modules.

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

### A. One Central Assistant

Users interact with one assistant through one unified interface. Conversations, task
understanding and approval, agent activity, permission requests, results, errors, and
cancellation states belong in that same experience. Agent Tasks are an internal
execution and audit mechanism, not a separate user-facing product.

### B. Reduce Application Fragmentation

LatentSpace helps users manage different everyday needs without constantly switching
between separate applications. It aims to reduce application, information, and action
fragmentation by keeping relevant work in one place.

### C. Connected Capabilities

Different capability areas should share relevant information when appropriate. For
example, a financial question may draw on recorded expenses, available funds, and
budgets, while a grocery request may consider budget and later record the confirmed
expense. Scheduling, notes, research, and finance are not meant to be isolated modules.

### D. Natural Interaction

Users should describe what they need in normal language. They should not need to
understand technical tools, internal task types, or orchestration details.

### E. Context-Aware Assistance

The assistant should use relevant conversations and stored information to provide
useful answers and assistance. AI memory is an important long-term capability; the
layered memory design described later in this document is proposed, not implemented.

### F. User Approval and Control

The assistant can prepare and perform actions, but actions requiring approval must be
approved by the user. The implemented agent already enforces understanding approval and
permission checks before sensitive or consequential work is carried out.

The approved C4.1 direction adds a **Permission Prompt Mode** setting with three options:
**Ask Every Time**, **Ask Only for Destructive Actions** (default), and **Never Ask**.
The selected mode controls when action approval prompts appear, but validation,
authorization, task scope, and system safety checks always remain in force. When a prompt
appears, the user can choose **Allow once**, **Allow for this task**, or **Deny**. This
setting is available in Settings.

### G. Transparent Answers

Important answers should explain where their information comes from, so users can
understand and verify the basis for an answer. Providing source-aware answers is
intended behavior; it is not fully implemented today.

### H. Local-First and Offline-Capable

Local AI models are the priority for the initial version. The initial version does not
depend on cloud AI models for inference. Core application functionality should remain
useful without internet access, user data should remain accessible locally, and users
should be able to keep using LatentSpace offline for extended periods, including weeks.

### I. User Data Ownership

Users should control, manage, export, restore, and delete their information. Intended
capabilities include accessing, viewing, editing, deleting, exporting, backing up, and
restoring data. These ownership capabilities are not yet implemented.

### J. Privacy and Security

Personal information must be protected, including notes, financial records,
appointments, conversations, AI memory, and other personal information. The assistant
should limit access to the information and services needed for a task. The intended
design requires encryption for locally stored data and for data transferred to cloud
services; specific encryption and security implementations are not yet finalized or
implemented.

### K. Optional Cloud Services

Cloud synchronization and backup should remain optional and account-based. Basic
application functionality must not depend on a cloud account. The long-term design
stores data locally, synchronizes when connectivity is available, and supports
encrypted cloud backup and recovery. Automatic synchronization is intended to combine
safe changes, preserve both versions when necessary, ask the user when a conflict
cannot be resolved safely, and never silently discard important information. No cloud
provider, backend service, or account system is implemented or selected today.

### L. Graceful Offline Behavior

Internet-dependent capabilities, such as web research, should handle unavailable
connectivity clearly. They should report that a capability is unavailable rather than
silently failing or inventing results. Local-first operation and graceful offline
behavior are separate concerns: local AI inference should keep working while
internet-dependent tools may be unavailable.

### M. Cross-Platform Direction

The product is designed toward multiple platforms, but only platforms that are actually
implemented and verified should be claimed as supported. Flutter is the primary
application framework. Today the Android target is the implemented one; the other
platform folders are standard Flutter scaffolding and are not verified.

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

The broader capability and milestone plan is tracked separately in
[`docs/roadmap/PROJECT_MILESTONES.md`](docs/roadmap/PROJECT_MILESTONES.md).

The intended development order is:

1. Build the application's main interfaces and navigation structure.
2. Implement the first Chat release: text conversations and messages without attachments.
3. Add attachments in Chat.
4. Implement voice input and output.
5. Implement voice commands.

These are planned stages unless the repository proves otherwise. Today the project has
a responsive application shell with four primary destinations (Home, Planner, Library,
Finances), a global Assistant overlay backed by the unified Chat experience, a Home
dashboard, a Settings screen with theme, text-size, and permission-prompt preferences,
and a task history view. Attachments, voice input and output, and voice commands are
**not implemented**.

Phase **C4.1** defines the first Chat release: a unified Chat
interface; text conversations and messages; local message persistence; streaming
responses; stop and continue behavior; generation error states; human-readable task
activity; understanding approval; permission requests; a configurable Permission Prompt
Mode setting (default: **Ask Only for Destructive Actions**); and explicitly starting
Agent Tasks from Chat. Attachments, voice input and output, voice commands, AI memory
implementation, cloud AI inference, and direct Chat tool execution outside the Agent
Coordinator are excluded from that first release. See
[`docs/architecture/C4_UNIFIED_ASSISTANT.md`](docs/architecture/C4_UNIFIED_ASSISTANT.md).
The first Chat release is implemented in the repository.

## Current Implementation Status

This section reflects the actual repository state, not the full product vision. The
project is currently an **agent and tooling foundation**, not the complete personal
assistant.

> Phases A, B, C1, C2, C3, and **C4.1** (unified assistant and conversations) are
> implemented. The unified Assistant is the primary product surface; the legacy Agent
> Task and history screens remain available as audit views.

### Implemented

- **M7 integration and release-readiness verification:** M0-M6 and M7-T1 through M7-T5
  are complete and unified natural-language routing is implemented. At the 2026-12-25
  M7 closeout, `flutter analyze` reported zero issues, 2,215 tests passed, and the
  Android debug APK built; no Android device was available then. The subsequent
  model-onboarding change passes `flutter analyze` and all 2,248 tests, and its debug
  APK built and installed. A physical smoke test on 2026-12-26 launched the app and
  displayed the Home and first-run setup screens on a Realme RMX3085 running Android
  13. Model download, native loading, inference, and performance remain unverified.

- **Responsive application shell:** compact layouts use a floating pill bottom bar with
  four primary destinations (Home, Planner, Library, Finances) and a center Assistant
  action; wide layouts use a `NavigationRail` instead, so navigation is never
  duplicated. Settings opens from the account action. Material 3 light and dark
  theming.
- **Global Assistant overlay:** a draggable sheet available from every primary page,
  backed by the unified Chat experience. It shows messages, streaming responses,
  understanding review, agent activity, errors, permission prompts, and cancellation,
  and preserves the conversation when collapsed or closed.
- **Home dashboard:** greeting, a single Assistant entry point, recent conversations,
  an assistant setup/status entry for the local model, and a recent finished-tasks
  list built from existing agent task data.
- **Settings:** System, Light, and Dark theme selection; a persistent text-size
  preference applied on top of platform (including non-linear) text scaling; the
  Permission Prompt Mode setting; and shortcuts to task history and assistant setup.
  Advanced model import and runtime diagnostics remain available under Troubleshooting.
- On-device inference bridge: `InferenceEngine` contract and `LiteRtEngine` over
  Android platform channels.
- **Local model setup and lifecycle:** a pinned Gemma 4 E2B artifact can be downloaded
  with resumable transfer, storage checks, file-size and SHA-256 verification.
  Selection is saved only after verification; subsequent launches check the saved
  model and load it through the shared inference coordinator after the first frame.
  Chat keeps drafts and explains when the model is not ready. Automated tests cover
  setup, retry, and readiness; physical-device model download and inference remain
  unverified.
- Android native LiteRT-LM handler with streaming tokens, cancellation, and resource
  cleanup.
- Android Storage Access Framework (SAF) **model importer** and Dart model-file
  manager. (This is model import only; it is not the workspace filesystem backend.)
- Advanced AI Runtime Test screen for importing, loading, and prompting a local
  `.litertlm` model, reachable from Settings > Troubleshooting.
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
- **Phase C3 agent workflow:** understanding review with correction/cancellation,
  permission decisions, live progress timeline, and cancel control - now integrated
  into the unified Assistant instead of a separate Agent Task screen; finished-task
  history list and detail views; and an idempotent app-private **development
  workspace** bootstrap (temporary-directory backend, no Android SAF).
- **Phase C4.1 unified assistant:** unified Chat interface and conversation storage
  (`conversations`, `conversation_messages`, and a nullable `agent_tasks.conversation_id`
  with database schema version 4), a Conversation Manager, an Agent Coordinator, a
  shared application-level Inference Coordinator, per-conversation streaming and
  cancellation, the configurable Permission Prompt Mode setting, and permission
  requests shown inside Chat.
- **Notes and Library (M2):** the notes table, DAO and domain service, Notes
  providers, read and write agent tools, and the Library UI (list, search, create,
  edit, confirmed soft delete, loading and safe error states).
- **Scheduling and Planner (M3):** three scheduling tables (events, reminders,
  to-dos) with a v6 → v7 migration that preserves existing data, a DST-correct time
  engine with bounded recurrence expansion, the scheduling domain service, 14 agent
  tools, local reminder notifications on Android and iOS behind a gateway, and the
  Planner UI (day-grouped agenda, create/edit, completion with undo, confirmed
  delete).
- **Research and Web Tools (M4):** SSRF-safe web fetching (http/https only, every
  hop re-checked against a public-address policy, with timeout, response-size,
  redirect and content-type limits), key-free DuckDuckGo HTML search with normalized
  results, main-content extraction, immutable source records (query, requested and
  final URL, fetch time, truncation), and the `web_search` and `read_webpage` agent
  tools over `ResearchService`. Both tools are `external` risk and require explicit
  per-call approval; returned page text is wrapped as untrusted content with a
  never-follow-instructions notice. Research is used through the Assistant; there is
  no dedicated research screen.
- **Personal Finance (M5):** finance category, transaction and budget tables with a
  v7 → v8 migration that preserves existing data, three typed DAOs, the `Money` value
  object (integer minor units with ISO 4217 currencies), `FinanceService` with typed
  errors and soft delete/restore, `FinanceSummary` figures with incomplete-data flags,
  13 finance agent tools (safe reads and permissioned writes), and the Finances screen
  (month switcher, per-currency summary, budget progress, day-grouped transactions,
  transaction/budget/category sheets, and safe loading, empty and error states).
- **Shared Memory (M6):** shared memory tables, typed domain service and DAOs, memory
  agent tools with workspace and sensitivity isolation, memory retrieval framing, and
  the Library memory UI.

### Planned / Not Yet Started

- **Systemwide soft delete and retention policy** (design only; retention durations are
  undecided).
- Attachments in Chat.
- Voice input and output.
- Voice commands.
- Android SAF workspace backend and workspace permission-review UI.
- Background/foreground-service execution and startup invocation of `RecoveryService`.
- The full 11-table domain schema described in the architecture documents. The current
  implemented schema is at version 9 and includes agent, conversation, notes,
  scheduling, finance, shared-memory and supporting tables.
- Semantic memory embeddings and meaning-based retrieval.
- Cloud synchronization, encrypted cloud backup/recovery, account management, and
  cross-device synchronization.
- Encryption of all personal data (local database encryption is a design goal).
- Final-result validation and atomic multi-record domain commits (long-term target).

### Explicitly Not Implemented

The following must **not** be assumed from this repository: systemwide soft
delete/retention,
personal finance management, attachment
support, voice input and output, voice commands, cloud synchronization, cloud backup and
recovery, account management, cross-device synchronization, encryption of all personal
data, a complete AI memory system, and semantic search.

## Technology Stack

- **Framework:** Flutter 3.50.1 (stable channel)
- **Language:** Dart 3.14.0
- **App version:** `1.2.0+19` (see `pubspec.yaml`)
- **Primary target:** Android (`com.latentspace.app`, Java 17, SDK 36 toolchain,
  minSdk from the Flutter default, currently 24). Other Flutter platform folders are
  present but not verified.
- **State management:** Riverpod (`flutter_riverpod` ^3.5.0)
- **UI system:** Material 3 (`material_ui` ^1.1.0)
- **Icons:** `material_symbols_icons` ^4.2960.0 (Material Symbols rounded set across the UI).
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
  The shared `InferenceCoordinator` serializes generation for Chat, Agent Tasks, and the
  runtime test screen. `ModelRuntimeController` owns the selected-model lifecycle,
  post-frame startup loading, and truthful readiness state consumed by Chat and Home.
- **Unified assistant (C4.1):** a Conversation Manager owns conversation/message
  lifecycle, an Agent Coordinator wraps `AgentRunner`, and `ChatController` composes
  them into one conversation surface used by both the Chat page and the global
  Assistant overlay. See
  [`docs/architecture/C4_UNIFIED_ASSISTANT.md`](docs/architecture/C4_UNIFIED_ASSISTANT.md).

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
│   │   ├── conversations/                     # Conversation Manager and message
│   │   │                                      #   lifecycle rules
│   │   ├── database/                          # Drift database, migrations, pragmas
│   │   │   ├── app_database.dart
│   │   │   ├── database_providers.dart
│   │   │   ├── daos/                          # Workspace, task, event, tool call,
│   │   │   │                                  #   snapshot, model, settings,
│   │   │   │                                  #   conversation
│   │   │   ├── tables/                        # Drift table definitions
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
│   │   ├── shell/                             # Responsive shell, floating nav bar,
│   │   │                                      #   navigation rail, assistant overlay
│   │   ├── chat/                              # Unified Chat: controller, page,
│   │   │                                      #   message/activity widgets
│   │   ├── planner/                           # Planner: agenda UI, providers, widgets
│   │   ├── library/                           # Library: notes list and editor
│   │   ├── finances/                          # Finances: summary, budgets,
│   │   │                                      #   transactions, categories
│   │   ├── overlay/                           # Permission prompt overlay helpers
│   │   ├── settings/                          # Settings page and theme/text-size/
│   │   │                                      #   permission-mode controllers
│   │   ├── agent/                             # Agent widgets: understanding review,
│   │   │   │                                  #   progress timeline, session state
│   │   ├── history/                           # Finished-task list and detail views
│   │   └── testing/                           # AI runtime test screen
│   │
│   └── shared/                                # Shared status/risk/approval helpers
│       └── widgets/                           # SectionHeader, EmptyState, StatusChip
│
├── android/app/src/main/kotlin/com/latentspace/app/
│   ├── MainActivity.kt                        # Registers platform channels
│   ├── InferenceChannelHandler.kt             # LiteRT-LM load / generate / cancel / close
│   └── ModelImportChannelHandler.kt           # SAF picker + streamed model copy
│
├── test/                                      # Unit, widget, database, filesystem,
│                                              #   agent, and UI tests
├── docs/architecture/                         # Architecture specifications
├── docs/roadmap/                              # Project milestone roadmap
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
| `com.latentspace/model_import` | MethodChannel | `pickAndImportModel`, `listImportedModels`, `deleteModel`, `getAvailableStorageBytes`, `getModelDirectoryPath`, `getDeviceProfile` |
| `com.latentspace/import_progress` | EventChannel | Import progress events (`status`, `progress`, `message`) |

Models are stored in the app-private directory `files/models/litert/` and are never
committed to Git.

### Application Identity and Existing Data

The Android application ID is `com.latentspace.app` (previously
`com.example.latentspace`). Android treats a changed application ID as a different
application, so a new build does **not** inherit the old app's private data:

- The Drift database lives at `<app support directory>/latentspace.sqlite`, which on
  Android resolves to the app's private files directory.
- Imported models live under `files/models/litert/` in the same private sandbox.
- Preferences, file snapshots, and other app-private files also stay in the old
  sandbox (`/data/user/0/com.example.latentspace/`).

No automatic migration is implemented. Keep the old app installed until its data has
been exported or backed up, and do not uninstall it before that; uninstalling the old
app deletes its private data.

### Database Foundation Notes

- The **implemented** schema is a Drift/SQLite database (agent, conversation, notes,
  scheduling, finance, shared-memory and supporting tables).
- Schema version `9`, with foreign keys enabled, WAL journal mode,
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
  permission policy: safe tools run automatically; destructive tools follow the
  selected Permission Prompt Mode; actions outside the approved scope must not run
  automatically; `sensitive` and `external` tools retain their per-call approval
  checks; and an explicit denial always blocks the action. The Permission Prompt Mode
  controls when prompts appear and does not remove validation, task-scope, or safety
  checks.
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
- [`docs/architecture/C4_UNIFIED_ASSISTANT.md`](docs/architecture/C4_UNIFIED_ASSISTANT.md)
- [`docs/architecture/RESEARCH_DESIGN.md`](docs/architecture/RESEARCH_DESIGN.md)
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
The M7 closeout build was `1.2.0` with version code `19` and application ID
`com.latentspace.app`. That closeout had no Android device available. A later build
verified installation, launch, and the first-run model setup screen on a Realme RMX3085
running Android 13. Model download, on-device inference, and performance remain
unverified.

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
