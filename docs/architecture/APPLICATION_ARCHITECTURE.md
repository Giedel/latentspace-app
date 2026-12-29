# LatentSpace Application Architecture & Technical Specification

**Version:** 1.6.0
**Status:** Architectural Specification (reconciled 2026-12-27 with M7-T7 and model lifecycle implementation)
**Target Platform:** Android (ARM64-v8a) — Primary: Xiaomi Pad 8 (Snapdragon 8s Gen 4), Baseline: Realme RMX3085 (Helio G95)  
**Framework:** Flutter (Dart 3.x) with Riverpod (3.x) State Management  
**Inference Engine:** On-device LiteRT-LM (Gemma 4 E2B IT) via Android Platform Channels  
**Local Database:** Embedded SQLite 3.x with WAL mode (implemented: schemaVersion 4, 10 tables including conversations and conversation messages)

---

## 1. Executive Overview & System Goals

**LatentSpace** is a general-purpose, local-first personal AI assistant designed to run entirely on-device without external cloud dependencies. It provides one central assistant through one unified Chat interface. It is not a coding-agent application, a collection of disconnected AI tools, or an extraction-only system; users do not need to understand internal tools or Agent Tasks.

The application uses on-device artificial intelligence (Google Gemma 4 E2B IT via LiteRT-LM) as the language model behind the unified assistant. On Android, first launch installs the pinned artifact through WorkManager, verifies its SHA-256 in app-private storage, and loads it through the shared `InferenceCoordinator`; Chat and Agent wait for application-wide model readiness. The current repository is an agent and tooling foundation; the extraction-oriented workflows described later in this document are legacy or proposed design, not the product identity. Messages can be spoken and answers read aloud (§7.1). A text file can be attached to a message (§7.2). Photos and OCR are planned and not implemented.

### Core Architectural Tenets

1. **Strictly Offline-First & Private:** Inference, natural language processing, and database transactions are designed to operate locally; OCR is planned. User personal data is intended to stay on the device unless the user explicitly chooses an optional cloud service.
2. **Human-in-the-Loop Approval:** The assistant explains what it understood and requests approval of that understanding before acting. Understanding approval grants no tool permissions. Tool permissions follow the persisted Permission Prompt Mode: Ask-for-risky runs `safe` and `change` tools automatically and prompts for destructive, sensitive, and external tools, and Auto runs every risk level without prompts. Validation, tool availability, explicit denial, hard blocks, cancellation, audit records, and safety rules apply in every mode. Agent Tasks remain internal execution and audit records.
3. **Atomic Multi-Record Database Commits:** When an approved workflow commits multiple domain records, all insertions, foreign-key associations, and status updates execute within a single atomic SQLite transaction (`BEGIN IMMEDIATE TRANSACTION` ... `COMMIT`). This is a long-term target for the proposed domain schema, not a claim that the domain tables are implemented.
4. **Task Execution Decoupled from the Conversation UI:** AI tasks execute independently of the unified conversation screen. A user may dispatch a task, navigate elsewhere, and return later; the task state and activity records remain intact. Agent Tasks are internal execution and audit records, while the conversation displays their activity. The unified text Chat surface is implemented; the agent tables described in §2 remain the execution records behind it.
5. **Multilingual & Code-Switching Fluency:** Seamless handling of English, Tagalog, and colloquial Taglish (e.g. mixed verb prefixes, Philippine Peso currency idioms, and localized time expressions).
6. **Feature-Based Modular Architecture:** Strict decoupling between UI components, Riverpod business logic, domain repositories, and the underlying native inference engine.
7. **Predictable Resource Footprint:** Adherence to physical hardware boundaries (Snapdragon 8s Gen 4 and Helio G95), dynamic RAM inspection, and zero memory leaks.

---

## 2. Current Implementation Status vs. Approved Direction

The actual implementation on `main` is the source of truth for current behavior. This
document keeps implemented functionality separate from approved future direction.

**Implemented today**

- Responsive application shell with four embedded destinations (Home, Planner, Library,
  Finances), a global Assistant overlay, and Settings (theme, text size, permission
  preset) reached from the account action.
- Unified text Chat (C4.1): conversations and messages persisted locally, streaming
  responses with a 500 ms persist throttle, stop, generation error states, understanding
  approval, permission prompts, human-readable activity, and explicitly starting Agent
  Tasks from Chat.
- Agent Task approval UI (understanding review and tool permission requests) rendered
  inside the Assistant overlay; Task History and Task Detail remain available as audit
  views (Phase C3). History opens from Home and Settings.
- Agent execution loop (`AgentRunner`) with understanding approval, bounded tool
  execution, cancellation, and persisted task/event/tool-call audit records (Phase C1).
- `AgentCoordinator` orchestrating tasks started from Chat. Workspace and filesystem are
  optional; filesystem tools are excluded from the registry when no filesystem is
  supplied.
- Risk-based tool permissions through the persisted Permission Prompt Mode
  (`ask_destructive` default, `never_ask`) (Phase C2/C4.1).
  Understanding approval grants no tools.
  Ask-for-risky runs `safe` and `change` tools automatically and prompts for the other risk levels,
  and Auto runs every risk level without prompts.
- General agent tool foundation (M1): tool capability/availability/environment
  filtering, an optional filesystem and snapshot service in `ToolContext`, structured
  outcomes for ordinary tool failures, and an app-scoped `createAgentToolRegistry`
  composition point for constructor-injected domain tools.
- Sandboxed filesystem tools with path safety, snapshots, and rollback (Phase B).
- On-device inference through `InferenceEngine`/`LiteRtEngine` (LiteRT-LM). Chat and
  Agent Tasks share the application-level `InferenceCoordinator`.
- Drift/SQLite schema **version 4** with 10 tables, including conversations and
  conversation messages (Phases A/C/C4.1).
- Startup recovery of interrupted Agent Tasks (`RecoveryService` called from `main()`).
- Idempotent app-private development workspace bootstrap (temporary-directory backend).

**Approved direction still not implemented**

- Systemwide soft delete and retention. Conversation and message `deleted_at` columns
  exist and conversations can be soft-deleted and restored, but retention durations,
  message restore UI, and reconcilement of the agent-table hard-delete cascades are
  pending.
- The remaining C4.1 refinements recorded as open questions in
  [`C4_UNIFIED_ASSISTANT.md`](C4_UNIFIED_ASSISTANT.md), including continue-generation
  behavior, long-conversation context policy, permanent purge behavior, and the
  transition policy for the legacy audit screens.

**Long-term proposed**

- Personal scheduling/reminders, notes, finance, and research domain tables.
- AI memory and semantic search.
- Optional cloud sync/backup and an account system.
- Photo attachments, encryption, and background scheduling.

See [`C4_UNIFIED_ASSISTANT.md`](C4_UNIFIED_ASSISTANT.md) for the approved C4.1 decisions
and open questions.

---

## 3. High-Level System Architecture & Layering

> **Status note:** The diagrams and module names in sections 3–11 describe the
> long-term target design. Implemented behavior is listed in §2 and in `README.md`.
> Several depicted pages, tables, and services (including the 11-table domain schema,
> GIE/OCR/STT, cloud sync, and encryption) are **not implemented**.

The application follows a 4-layer architecture with unidirectional data flow:

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                             PRESENTATION LAYER                              │
│   DashboardPage │ TasksPage │ SchedulePage │ FinancePage │ ProfileHistoryPage│
│       AssistantSheet │ ReviewReportCard │ FloatingNavBar │ InputBar         │
└──────────────────────────────────────┬──────────────────────────────────────┘
                                       │ Watches state / Dispatches user events
                                       ▼
┌─────────────────────────────────────────────────────────────────────────────┐
│                           APPLICATION & STATE LAYER                         │
│   Riverpod Notifiers & AsyncNotifiers (DashboardNotifier, TasksNotifier,   │
│   FinanceNotifier, AssistantChatNotifier, ValidationNotifier, HistoryNotifier)│
└──────────────────┬───────────────────────────────────┬──────────────────────┘
                   │ Calls domain operations           │ Subscribes to streams
                   ▼                                   ▼
┌─────────────────────────────────────────────────────────────────────────────┐
│                                DOMAIN LAYER                                 │
│   Entities & Value Objects: Task, ScheduleEvent, Reminder, FinanceRecord,   │
│   AiAction, ActionEvent, PendingValidationRecord, IntentDefinition          │
│   Services: GieExtractionService, MultiIntentDecomposer, TaglishNormalizer  │
│   Repository Interfaces: IFinanceRepo, ITaskRepo, IScheduleRepo,            │
│                          IReminderRepo, IAiActionRepo, IValidationRepo      │
└──────────────────┬───────────────────────────────────┬──────────────────────┘
                   │ Reads & Writes data               │ Executes inference
                   ▼                                   ▼
┌─────────────────────────────────────────────────────────────────────────────┐
│                        DATA & INFRASTRUCTURE LAYER                          │
│   Repositories: FinanceRepository, TaskRepository, ScheduleRepository,      │
│                 ReminderRepository, AiActionRepository, ValidationRepository│
│   Local SQLite Database: 11 Tables (WAL mode, PRAGMA foreign_keys = ON)     │
│   AI Runtime Subsystem: LiteRtEngine (Gemma 4 E2B IT via Platform Channels) │
│   Media Engines: Native Audio Recorder (STT) & Camera/ML Kit OCR Engine     │
│   Device Integration: Android Calendar Provider Sync Bridge                 │
└─────────────────────────────────────────────────────────────────────────────┘
```

---

## 4. Feature-Based Architecture & Module Responsibilities

The codebase is organized by business feature rather than technical type.

> **Note:** The tree below is the long-term target layout. The implemented layout today
> is described in `README.md` §Architecture and uses
> `lib/features/{shell,home,chat,agent,history,settings,testing,planner,library,finances}`
> plus `lib/core/{ai,database,conversations,filesystem,preferences,services,theme,constants}`.

```
lib/
├── core/                               # Cross-cutting infrastructure
│   ├── ai/
│   │   ├── prompts/                    # Few-shot prompts, system instructions, schemas
│   │   ├── parser/                     # GIE JSON extractor, fallback regex, sanitizers
│   │   └── runtime/                    # [IMPLEMENTED] LiteRtEngine, interfaces, model manager
│   ├── database/                       # Database client, 11 table DAOs, migrations
│   ├── services/                       # Audio recording, OCR processor, permissions
│   ├── sync/                           # Android Calendar sync engine & conflict resolution
│   ├── theme/                          # [IMPLEMENTED] Light/Dark theme configuration
│   └── constants/                      # [IMPLEMENTED] Global constants & routing keys
└── features/                           # Business domain features
    ├── dashboard/                      # Main screen: overview metrics & quick actions
    ├── tasks/                          # Task management (`domain_admin_tasks`)
    ├── schedule/                       # Calendar views (`schedule_events`)
    ├── reminders/                      # Alerts & notifications (`reminders`)
    ├── finance/                        # Expenses, income, budget (`domain_finance_ledger`)
    ├── assistant/                      # Conversational UI, streaming, action dispatch
    ├── validation/                     # AI Result Review and Approval (`pending_validation_records`)
    └── history/                        # Profile -> Task activity history (`core_ai_actions`)
```

---

## 5. Riverpod State Management & Data Flow

### 5.1 Implemented Dependency Flow (Verified 2026-12-15)

This is the graph the application actually wires today. It is assembled in
`lib/main.dart`, `lib/core/database/database_providers.dart`,
`lib/core/services/service_providers.dart`, and
`lib/core/services/agent_workspace_providers.dart`.

```
main()
├── AppDatabase.open() ──► appDatabaseProvider (overridden in ProviderScope)
│   ├── 8 DAOs ──► 5 repositories + ConversationManager
│   └── RecoveryService.recoverInterruptedTasks()
├── SettingsRepository(settingsDao) ──► AppPreferences ──► theme / text-scale overrides
└── ProviderScope ──► LatentSpaceApp ──► AppShell

inferenceEngineProvider (LiteRtEngine)
└── inferenceCoordinatorProvider (InferenceCoordinator)
    ├── AgentRunner
    └── ChatController

toolRegistryProvider (filesystem tools)
└── AgentRunner

agentTaskRepositoryProvider ─┐
agentEventRepositoryProvider ├──► AgentRunner ──► AgentCoordinator
agentToolCallDaoProvider ────┤                         ▲
settingsRepositoryProvider ──┘                         │
                                        agentWorkspaceProvider
                                        (loaded only when filesystem access is enabled)
```

- **Database initialization:** `main()` opens one `AppDatabase` and passes it to
  `ProviderScope` by overriding `appDatabaseProvider`. It runs
  `RecoveryService(database).recoverInterruptedTasks()` before the first frame and loads
  `AppPreferences` through `SettingsRepository(database.settingsDao)`. A
  `recoveryServiceProvider` also exists, but `main()` constructs the service directly.
- **Database providers:** `appDatabaseProvider` exposes the DAOs
  (`workspaceDaoProvider`, `agentTaskDaoProvider`, `agentEventDaoProvider`,
  `agentToolCallDaoProvider`, `fileSnapshotDaoProvider`, `conversationDaoProvider`,
  `modelDaoProvider`, `settingsDaoProvider`). Repositories
  (`workspaceRepositoryProvider`, `agentTaskRepositoryProvider`,
  `agentEventRepositoryProvider`, `modelRepositoryProvider`,
  `settingsRepositoryProvider`) depend on their DAOs, and
  `conversationManagerProvider` wraps `ConversationDao`.
- **Repositories versus services:** repositories own database queries.
  `ConversationManager` wraps `ConversationDao` and owns conversation/message rules
  (lifecycle, soft delete, title generation). Application services above them own
  behavior: `InferenceCoordinator` for runtime access, `AgentRunner` for the execution
  loop, `AgentCoordinator` for workspace loading and cancellation, and `RecoveryService`
  for startup recovery.
- **Inference:** `inferenceEngineProvider` creates the `LiteRtEngine`;
  `inferenceCoordinatorProvider` wraps it. Chat replies and Agent Task generation both
  go through this coordinator.
- **Agent wiring:** `agentRunnerProvider` injects the coordinator, tool registry,
  task/event repositories, tool-call DAO, and settings repository.
  `agentCoordinatorProvider` injects the runner and `agentWorkspaceProvider.future`.
  `agentWorkspaceProvider` provisions `AgentWorkspace` from `AgentWorkspaceBootstrap`
  (workspace repository, file-snapshot DAO, base directory) only when a task requests
  filesystem access.
- **Controllers and UI:** `chatControllerProvider` reads
  `conversationManagerProvider`, `inferenceCoordinatorProvider`,
  `agentCoordinatorProvider`, and the task/event repositories and tool-call DAO for its
  audit streams. `assistantOverlayControllerProvider` and
  `shellNavigationControllerProvider` drive the shell. Settings controllers read
  `settingsRepositoryProvider`. History providers read the task/event repositories and
  tool-call DAO.
- **Not one linear chain:** Chat reaches the inference coordinator for plain replies and
  the agent coordinator for Agent Tasks; audit views read repositories directly; the
  model-loading infrastructure remains available through the shared runtime services.

The future General Agent Foundation (M1) is not part of this implemented graph.

### 5.2 Long-Term Provider Taxonomy (Proposed)

1. **`Notifier` / `AsyncNotifier` (State Controllers):**
   - Used for all mutable feature state (e.g., `TasksNotifier`, `FinanceNotifier`, `AssistantChatNotifier`, `ValidationNotifier`).
   - State classes are strictly immutable and define `copyWith(...)` methods.
2. **`StreamProvider` (Reactive SQLite Queries):**
   - Listens to SQLite table changes (via Drift streams or table notification channels).
   - Automatically updates UI when new records are committed (e.g., `watchPendingValidationsProvider`, `watchMonthlyLedgerProvider`).
3. **`Provider` (Dependency Injection):**
   - Injects repository implementations, database singletons, and inference engine instances.

---

## 6. On-Device AI Assistant

### 6.1 Approved Model Role

LatentSpace uses Google's **Gemma 4 E2B IT** model (executed via LiteRT-LM on Android) as the on-device language model for a **general-purpose, local-first personal assistant**. The model is not limited to structured extraction and is not positioned as an open-ended chatbot product; it serves the unified Chat assistant.

**Status:** The first C4.1 text Chat release is implemented (see §2). The extraction-oriented prompts and review workflow in §6.2 and §8 remain legacy or proposed design, not current Chat behavior.

### 6.2 Legacy Generative Information Extraction (GIE) Design (Not Implemented)

An earlier extraction-oriented design classified user input into one or more operational intents and produced a review report plus staged domain records. This design is retained for reference and is **not implemented** (see §2 and §3). It is not the approved product identity and not the normal unified Chat behavior.

In that design, missing essential information triggered a clarification request. When information was sufficient, the model generated the structured payload:

```json
{
  "review_report": {
    "original_request": "Nagbayad ako ng 350 para sa grab kanina tapos remind me to call Mom at 8pm",
    "identified_intents": ["LOG_EXPENSE", "SET_REMINDER"],
    "detected_values": {
      "amount": "₱350.00",
      "merchant": "Grab",
      "category": "Transportation",
      "reminder_title": "Call Mom",
      "reminder_time": "Today at 8:00 PM"
    },
    "intended_actions": [
      "Record an expense of ₱350.00 under Transportation",
      "Schedule a notification alert for 8:00 PM tonight"
    ],
    "uncertain_information": [
      "Payment method was not explicitly mentioned; defaulted to CASH based on past profile routine"
    ],
    "warnings": []
  },
  "proposed_records": [
    {
      "domain": "FINANCE",
      "intent": "LOG_EXPENSE",
      "data": {
        "amount_minor": 35000,
        "currency": "PHP",
        "category": "Transportation",
        "merchant": "Grab",
        "payment_method": "CASH",
        "transaction_timestamp": 1764096000000
      }
    },
    {
      "domain": "REMINDERS",
      "intent": "SET_REMINDER",
      "data": {
        "title": "Call Mom",
        "trigger_time": 1764100800000
      }
    }
  ]
}
```

### 6.3 Action Event Logging Guidelines
- Observable milestones are persisted as structured events. The current agent uses `agent_events`; the older target design named `ai_action_events` (see §10.1).
- **No Per-Token Logging:** Tokens emitted over the Flutter `EventChannel` are streamed directly into UI state; they are **never written to disk per token**.
- **No Hidden Chain-of-Thought:** Internal model reasoning is omitted. Only observable progress and final output are logged.

### 6.4 Agent Tool Foundation (M1, Implemented)

The tool layer is general rather than filesystem-specific:

- `AgentTool` exposes `availability` (`ToolAvailability`) declaring required
  `ToolCapability` values. `ToolEnvironment` describes the capabilities available for one
  task, and `ToolRegistry.availableIn(environment)` filters the registry.
- `ToolCapability.fileSystem` is the only capability currently defined. The five
  filesystem tools declare it; domain tools do not.
- `ToolContext` carries per-call dependencies: optional `fileSystem`, optional
  `snapshots`, and task, workspace, and tool-call identifiers. Tools call
  `requireFileSystem()`, `requireTaskId()`, or `requireSnapshots()` and fail with a clear
  `ToolExecutionException` when a dependency is missing.
- `createAgentToolRegistry` is the single app-scoped composition point. Domain tools
  receive services through constructors; tools never look up providers, repositories, or
  the database.
- `ToolExecutor` validates arguments before policy evaluation and execution. Ordinary
  tool failures produce a `ToolExecutionOutcome` with a stable `ToolErrorCode`
  (`unknown_tool`, `invalid_arguments`, `permission_denied`, `execution_failed`), a safe
  model message, a user message, and an internal `ToolDiagnostic`. For rejected arguments
  the model also gets the validator's reason, so it can correct the call. Audit JSON
  persists only the status, code, safe message, and capped exception type.

---

## 7. Multimodal Input Processing Pipeline (Partly Planned)

### 7.1 Speech (Implemented on Android)

- `SpeechService` (`lib/core/speech/`) listens and speaks through `SpeechChannelHandler.kt`.
  It uses only Android's on-device recognizer (Android 12 and later) and voices that need no
  network. On other devices the buttons are not shown. The app stores no audio.
- A spoken message goes into the text field, where the user can correct it. The setting
  "Send spoken messages at once" (off by default) sends it directly. Either way it takes the
  same path as a typed message, with the same permission rules.
- Listening stops when the assistant panel closes or the app is left. The assistant speaks only in
  a voice conversation; answers in the chat are not read aloud.

#### Voice conversation

Holding the assistant button opens a conversation in which both sides talk
(`VoiceConversationController`, `VoiceConversationView`). It is a voice for the chat: each
message goes through `ChatController` and is saved.

- **Listening:** `ConversationAudio.kt` keeps the microphone open. From Android 13 the app
  records in call mode with echo cancelling and hands the sound to the on-device recognizer, so
  the user is heard while the assistant talks. If the device or its recognizer cannot do that,
  listening pauses while it talks and a tap interrupts. No sound is stored.
- **Language:** `SpeechLanguage.kt` uses the device language, or another region of it when Android
  has no offline recognition for that region. If Android can download it, the app offers that
  (Android 13 and later). Dictation uses the same choice.
- **Turns:** `SpokenTurns` ignores the assistant's own words. Two new words, or "stop", end its
  turn: reading stops, and the answer written so far stays in the chat. Words said before any
  answer are added to the request. A running Agent Task is not stopped; what was said meanwhile
  is sent after its result.
- **Answers:** `SentenceCutter` reads each sentence as soon as it is written.
- **Path:** a conversation always uses direct chat (`AI_RUNTIME_DESIGN.md` §13.5), also when
  `DIRECT_CHAT` is off, because sorting each message first takes too long. Tool permissions and
  audit are the same. An approval needs a tap, so a misheard word cannot allow anything.
- It ends when the app is left or another app, such as a phone call, needs the sound.

#### Natural voices

In a conversation the assistant speaks with Android's voice, or with one the user downloaded under
Settings > Assistant voice (Android 9 and later).

- **Catalog:** `voicePacks` lists each file with a fixed revision, size and SHA-256. Its recordings
  in `assets/voices/` let the user hear every voice before a download.
- **Download:** `VoiceDownloadWorker` resumes after an interruption and installs a file only when
  its SHA-256 is right. It shares `ResumableDownload` with the assistant's model.
- **Speaking:** `NaturalVoice.kt` runs MediaPipe's text-to-speech on the device and plays the
  sound while the rest is being made. It measures how fast the phone makes this text, and waits just
  long enough before the first sound that the speech has no gaps. `FastCores` keeps this work on
  the fastest cores of the device. It plays as a call, so that the echo is removed. The model is
  released after a minute without use and when the app is left. If the voice cannot start,
  Android's voice reads the text.
- **Slow devices:** `keepsUp` measures a voice once on each device, without a sound, and
  `VoicePace` keeps the result beside the voice file. If one second of speech takes more than 0.6
  seconds, conversations use Android's voice, because the assistant's writing slows speech down
  further. The page and Settings say so, and the user can choose the voice anyway. A slow voice
  still speaks when Android has no offline voice.
- **Privacy:** no text leaves the device. MediaPipe's usage reporting is excluded from the build in
  `android/app/build.gradle.kts`; keep it that way when the library is updated.
- `PlatformSpeechService` reads the choice before each text, so callers do not know about voices.

### 7.2 Attached Text Files (Implemented)

- The user picks one file with the system file dialog (`FileChooser`). `AttachedText`
  (`lib/core/ai/agent/`) accepts UTF-8 text up to 1 MB and keeps the beginning, about 1,200
  estimated tokens. The composer and the prompt both say when a file was cut.
- The text goes with that message to the model, between the untrusted-content markers used for
  web pages. It is data: it grants no permission, and only the typed message counts as the
  user's words. The intent router is told that a file exists but does not read it.
- The text is not stored. The saved message only names the file, so a chat that is opened again
  no longer knows what was in it.

### 7.3 Long-Term Design

The long-term design describes three input channels that converge into the unified
assistant. Receipt-image attachments are planned and **not implemented**; the current
repository has no OCR dependency.

The earlier pipeline is retained as a reference for the planned multimodal path. The
normalization layer remains useful; the final stage is reconciled to the unified
assistant services rather than the legacy validation store.

```
┌──────────────────┐     ┌──────────────────────┐     ┌───────────────────────┐
│   Text Input     │     │ Speech-to-Text (STT) │     │  Receipt Image Input  │
│ (Chat Textfield) │     │ (On-device Whisper)  │     │ (Camera / ML Kit OCR) │
└────────┬─────────┘     └──────────┬───────────┘     └───────────┬───────────┘
         │                          │                             │
         │ Plain text string        │ Transcribed text            │ Extracted text blocks
         ▼                          ▼                             ▼
┌─────────────────────────────────────────────────────────────────────────────┐
│                    TAGLISH & CURRENCY NORMALIZATION LAYER                   │
│ • Replaces colloquial number words ("singkwenta" -> 50, "isang libo"-> 1000)│
│ • Standardizes currency symbols (PHP, Php, ₱, pesos -> PHP)                │
│ • Anchors relative dates ("kanina", "bukas", "mamaya", "sa Lunes")          │
└──────────────────────────────────────┬──────────────────────────────────────┘
                                       │
                                       ▼ Standardized Prompt Context
┌─────────────────────────────────────────────────────────────────────────────┐
│                     ASSISTANT INFERENCE (LiteRT-LM)                         │
│                        Gemma 4 E2B IT Local Inference                       │
└──────────────────────────────────────┬──────────────────────────────────────┘
                                       │
                                       ▼ Assistant response / task activity
┌─────────────────────────────────────────────────────────────────────────────┐
│        CONVERSATION MANAGER / AGENT COORDINATOR (PLANNED)                   │
└─────────────────────────────────────────────────────────────────────────────┘
```

---

## 8. AI Result Review and Approval Process & Atomic Transactions (Legacy Proposed Workflow)

> **Status note:** This section documents the earlier extraction-oriented review-report
> and atomic-commit design. It is **not implemented** (the 11-table domain schema and
> `pending_validation_records` are proposed), and it is **not** the central unified Chat
> design. C4.1 Chat uses understanding approval and permission requests, with the Agent
> Coordinator handling task execution. The workflow below is retained as legacy/proposed
> reference and must not be presented as current behavior.

### 8.1 The Review Report Contents

In this legacy/proposed workflow, the AI prepares a clear review report explaining what it understood and what it intends to do. It includes:
1. **User's Original Request:** The exact input text, voice transcription, or receipt summary.
2. **Identified Intents:** Goals recognized (e.g. `LOG_EXPENSE`, `CREATE_TASK`).
3. **Detected Values & Information:** Amounts, entities, dates, times, categories.
4. **Selected Categories & Classifications:** Classification justifications.
5. **Actions Intended:** Explicit operations the AI plans to perform.
6. **Proposed Domain Records:** The structured tasks, expenses, events, and reminders.
7. **Uncertain Information & Clarification:** Items where confidence is low or assumptions were made.
8. **Warnings & Attention Items:** Items that may need user attention (e.g. potential duplicates, past dates).

> **Missing Information Policy:** If essential information is missing, the AI **must not silently make important assumptions**. It asks the user for clarification before presenting the report for approval.

### 8.2 Legacy Proposed 8-Step Workflow

```
1. AI receives user request (text, voice, receipt)
   │
   ▼
2. AI processes request and performs internal execution steps (STT, OCR, GIE)
   │
   ▼
3. AI completes execution of the entire task (execution_status: 'completed')
   │
   ▼
4. AI prepares complete AI Review Report and stages proposals in `pending_validation_records`
   │
   ▼
5. User reviews the complete report in the review UI
   │
   ▼
6. User modifies any part if desired (values, categories, dates, descriptions, or removes items)
   │
   ▼
7. User approves the complete result OR rejects it (All-or-Nothing Decision)
   │
   ├── [REJECT] ──► Report and all pending records marked 'rejected'. Zero domain writes.
   │
   └── [APPROVE] ──► User's final approved/edited values committed together
                      │
                      ▼
8. All approved records saved together in a single atomic SQLite transaction
```

### Inviolable Rules (Legacy Proposed Workflow):
- **Approval applies to the complete AI task result, not individual records:** Individual proposed records can be edited or removed from the report, but cannot be independently committed.
- **Preservation of Original Report & Edits:** The original request (`raw_user_prompt`), AI review report (`review_report`), original proposed values (`proposed_payload`), and user-modified values (`edited_payload`) are all persisted in SQLite during the approval transaction so History always reflects both what the AI proposed and what the user changed.
- **Atomic Database Commit & Pre-Commit Verification:** Before committing, the transaction verifies the task is awaiting approval (`execution_status = 'completed' AND validation_status = 'pending'`), all proposals belong to the latest attempt and have valid final dispositions (`'approved'`, `'edited_and_approved'`, or `'rejected'` if removed), domain data passes validation, and no proposal has been committed previously. All approved records, user edits, foreign keys, and status updates execute within a single `BEGIN IMMEDIATE TRANSACTION` ... `COMMIT` block.
- **Interrupted Approval Recovery:** If the app closes or the process is killed during approval, SQLite WAL either completes the `COMMIT` (UI shows **Approved** on relaunch; idempotency guards prevent re-commit) or rolls back cleanly (UI keeps task **Awaiting Approval** with zero partial domain writes).

---

## 9. Core Features & Domain Boundaries

> **Status note:** Sections 9.1–9.5 describe the proposed long-term domain design (the
> 11-table schema). They are **not implemented** and are not the central assistant
> surface. Section 9.6 is the C4.1 unified Chat direction, implemented for the first text
> release.
> Section 9.7 describes the currently implemented audit views.

### 9.1 Dashboard (Shell Implemented; Widgets Proposed)
- **Responsibility:** Aggregates top-level operational health and daily schedules.
- **Status:** The application shell and Home dashboard exist. The specific operational widgets below are proposed and not implemented.
- **Components:** Next 3 scheduled events, urgent tasks, today's spend vs. budget, and the pending validation drawer.

### 9.2 Tasks (`domain_admin_tasks`) (Proposed)
- **Responsibility:** Task tracking, priority ordering, checklist workflows.
- **Fields:** Title, description, due date, completion timestamp (`completed_at`), priority (`low`, `medium`, `high`, `urgent`), status (`todo`, `in_progress`, `completed`, `cancelled`), recurrence rule (RRULE).

### 9.3 Scheduling (`schedule_events`) (Proposed)
- **Responsibility:** Time-blocked calendar events, meetings, and appointments.
- **Fields:** Title, location, start time, end time, is_all_day, recurrence rule, device calendar sync mapping.

### 9.4 Reminders (`reminders`) (Proposed)
- **Responsibility:** Actionable alerts that trigger native Android notifications at a specific time.
- **Fields:** Title, trigger time, notification status, enabled toggle, notification ID, foreign keys to linked tasks or schedule events.

### 9.5 Finance Ledger (`domain_finance_ledger`) (Proposed)
- **Responsibility:** Tracking personal expenses, income, payment accounts, and monthly category budgets.
- **Fields:** Transaction type (`EXPENSE`, `INCOME`, `TRANSFER`), amount stored in integer minor units (`amount_minor`), currency (`PHP`), category, merchant, payment method, receipt image path, notes.

### 9.6 Conversational AI Interface (Unified Chat — Implemented C4.1 First Release)
- **Responsibility:** The single user-facing assistant surface. It renders user and assistant messages, task understanding and approval, human-readable agent activity, permission requests governed by the selected Permission Prompt Mode, results, errors, and cancellation states in one conversation.
- **Architecture Note:** Chat and Agent Tasks are not separate products. Agent Tasks remain internal execution and audit records. `ConversationManager` owns conversation/message state, `AgentCoordinator` owns task execution, `InferenceCoordinator` owns runtime access, and `ToolExecutor` owns tool validation, authorization, and execution. The first text release is implemented. Approval and permission UI live inside the Assistant overlay; Task History and Task Detail remain audit views. Systemwide retention is still pending.

### 9.7 Task History
- **Responsibility:** Administrative audit view for past agent tasks.
- **Features:** Lists finished tasks, chronological event timelines, tool risk/approval details, and final results. Task history is separate from conversation messages.
- **Deletion rule:** Deleting a conversation must not delete linked Agent Tasks or their audit records (C4.1). Current code hard-deletes task-related records when a task is deleted; this must be reconciled during the soft-delete implementation.

---

## 10. Local Database Architecture & SQLite Schema Design

LatentSpace uses a local **SQLite** database managed via **Drift** (type-safe Dart ORM) or `sqflite`. The database runs fully offline with foreign key constraints enabled.

### 10.1 Proposed 11-Table Target Inventory

> **Implementation status:** the implemented schema is **version 4** with 10 tables,
> including `conversations` and `conversation_messages` (see
> [`DATABASE_DESIGN.md`](DATABASE_DESIGN.md) §1.1–§1.2). The 11 tables below are the
> proposed long-term target, not implemented.

| # | Table Name | Category | Primary Responsibility |
| :--- | :--- | :--- | :--- |
| 1 | **`core_ai_actions`** | AI Subsystem | Central record for every AI request; tracks execution/validation lifecycle and stores review report. |
| 2 | **`ai_action_events`** | AI Subsystem | Granular observable activity and progress milestone log, partitioned by `attempt_number`. |
| 3 | **`pending_validation_records`**| Validation Subsystem | Dedicated staging for proposed domain mutations awaiting unified user approval. |
| 4 | **`domain_finance_ledger`** | Domain Subsystem | Financial ledger (income, expenses, transfers) with minor currency units. |
| 5 | **`domain_admin_tasks`** | Domain Subsystem | Administrative tasks with separate due and completion timestamps. |
| 6 | **`schedule_events`** | Domain Subsystem | Time-blocked calendar events with Android Calendar sync status. |
| 7 | **`reminders`** | Domain Subsystem | Time-based notification alert triggers with Android notification IDs. |
| 8 | **`user_context_memory`** | Personalization | Semantic user preferences, routines, and administrative facts. |
| 9 | **`memory_embeddings`** | Personalization | Decoupled vector embeddings with model dimensionality metadata. |
| 10 | **`action_dependencies`** | Workflow | Directed acyclic graph (DAG) enforcing parent/child task execution order. |
| 11 | **`intent_registry`** | Metadata | Catalog of supported intents, required fields, and default schemas. |

### 10.2 Table Schema Specifications

```sql
PRAGMA foreign_keys = ON;
PRAGMA journal_mode = WAL;
PRAGMA synchronous = NORMAL;
PRAGMA busy_timeout = 5000;

-- 1. AI Actions
CREATE TABLE core_ai_actions (
    id TEXT PRIMARY KEY,
    input_type TEXT NOT NULL CHECK (input_type IN ('TEXT', 'VOICE', 'RECEIPT_IMAGE')),
    media_path TEXT,
    raw_user_prompt TEXT NOT NULL,
    normalized_prompt TEXT,
    target_domains TEXT NOT NULL DEFAULT '[]',
    primary_intent TEXT,
    execution_status TEXT NOT NULL DEFAULT 'pending'
        CHECK (execution_status IN ('pending', 'running', 'completed', 'failed', 'interrupted', 'cancelled')),
    validation_status TEXT NOT NULL DEFAULT 'pending'
        CHECK (validation_status IN ('not_required', 'pending', 'approved', 'rejected', 'edited_and_approved')),
    attempt_count INTEGER NOT NULL DEFAULT 1 CHECK (attempt_count > 0),
    error_details TEXT,
    review_report TEXT,
    created_at INTEGER NOT NULL,
    started_at INTEGER,
    completed_at INTEGER,
    validated_at INTEGER
);

-- 2. AI Action Events
CREATE TABLE ai_action_events (
    id TEXT PRIMARY KEY,
    action_id TEXT NOT NULL REFERENCES core_ai_actions(id) ON DELETE CASCADE,
    sequence_number INTEGER NOT NULL,
    attempt_number INTEGER NOT NULL DEFAULT 1 CHECK (attempt_number > 0),
    event_type TEXT NOT NULL,
    description TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'running' CHECK (status IN ('running', 'success', 'failed', 'cancelled')),
    started_at INTEGER NOT NULL,
    completed_at INTEGER,
    error_details TEXT,
    metadata TEXT
);

-- 3. Pending Validation Records
CREATE TABLE pending_validation_records (
    id TEXT PRIMARY KEY,
    action_id TEXT NOT NULL REFERENCES core_ai_actions(id) ON DELETE CASCADE,
    attempt_number INTEGER NOT NULL DEFAULT 1 CHECK (attempt_number > 0),
    target_domain TEXT NOT NULL CHECK (target_domain IN ('FINANCE', 'TASKS', 'SCHEDULE', 'REMINDERS')),
    proposed_payload TEXT NOT NULL,
    edited_payload TEXT,
    confidence_score REAL NOT NULL DEFAULT 1.0 CHECK (confidence_score >= 0.0 AND confidence_score <= 1.0),
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected', 'edited_and_approved', 'superseded')),
    committed_domain_id TEXT,
    created_at INTEGER NOT NULL,
    resolved_at INTEGER
);

-- 4. Finance Ledger
CREATE TABLE domain_finance_ledger (
    id TEXT PRIMARY KEY,
    action_id TEXT REFERENCES core_ai_actions(id) ON DELETE SET NULL,
    pending_record_id TEXT REFERENCES pending_validation_records(id) ON DELETE SET NULL,
    transaction_type TEXT NOT NULL CHECK (transaction_type IN ('EXPENSE', 'INCOME', 'TRANSFER')),
    amount_minor INTEGER NOT NULL CHECK (amount_minor > 0),
    currency TEXT NOT NULL DEFAULT 'PHP',
    category TEXT NOT NULL,
    subcategory TEXT,
    merchant TEXT,
    payment_method TEXT NOT NULL CHECK (payment_method IN ('CASH', 'GCASH', 'MAYA', 'CREDIT_CARD', 'BANK_TRANSFER')),
    transaction_timestamp INTEGER NOT NULL,
    receipt_image_path TEXT,
    notes TEXT,
    is_deleted INTEGER NOT NULL DEFAULT 0,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL
);

-- 5. Admin Tasks
CREATE TABLE domain_admin_tasks (
    id TEXT PRIMARY KEY,
    action_id TEXT REFERENCES core_ai_actions(id) ON DELETE SET NULL,
    pending_record_id TEXT REFERENCES pending_validation_records(id) ON DELETE SET NULL,
    title TEXT NOT NULL,
    description TEXT,
    due_date INTEGER,
    completed_at INTEGER,
    status TEXT NOT NULL DEFAULT 'todo' CHECK (status IN ('todo', 'in_progress', 'completed', 'cancelled')),
    priority TEXT NOT NULL DEFAULT 'medium' CHECK (priority IN ('low', 'medium', 'high', 'urgent')),
    recurrence_rule TEXT,
    tags TEXT,
    is_deleted INTEGER NOT NULL DEFAULT 0,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL
);

-- 6. Schedule Events
CREATE TABLE schedule_events (
    id TEXT PRIMARY KEY,
    action_id TEXT REFERENCES core_ai_actions(id) ON DELETE SET NULL,
    pending_record_id TEXT REFERENCES pending_validation_records(id) ON DELETE SET NULL,
    title TEXT NOT NULL,
    location TEXT,
    start_time INTEGER NOT NULL,
    end_time INTEGER NOT NULL CHECK (end_time >= start_time),
    is_all_day INTEGER NOT NULL DEFAULT 0 CHECK (is_all_day IN (0, 1)),
    recurrence_rule TEXT,
    device_calendar_event_id INTEGER,
    sync_status TEXT NOT NULL DEFAULT 'local_only' CHECK (sync_status IN ('local_only', 'synced', 'dirty', 'sync_failed')),
    last_synced_at INTEGER,
    is_deleted INTEGER NOT NULL DEFAULT 0,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL
);

-- 7. Reminders
CREATE TABLE reminders (
    id TEXT PRIMARY KEY,
    action_id TEXT REFERENCES core_ai_actions(id) ON DELETE SET NULL,
    pending_record_id TEXT REFERENCES pending_validation_records(id) ON DELETE SET NULL,
    task_id TEXT REFERENCES domain_admin_tasks(id) ON DELETE CASCADE,
    event_id TEXT REFERENCES schedule_events(id) ON DELETE CASCADE,
    title TEXT NOT NULL,
    trigger_time INTEGER NOT NULL,
    notification_status TEXT NOT NULL DEFAULT 'pending' CHECK (notification_status IN ('pending', 'scheduled', 'triggered', 'dismissed', 'snoozed')),
    is_enabled INTEGER NOT NULL DEFAULT 1 CHECK (is_enabled IN (0, 1)),
    notification_id INTEGER NOT NULL UNIQUE,
    snooze_count INTEGER NOT NULL DEFAULT 0,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL
);

-- 8. User Context Memory
CREATE TABLE user_context_memory (
    id TEXT PRIMARY KEY,
    memory_type TEXT NOT NULL CHECK (memory_type IN ('fact', 'preference', 'routine', 'financial_rule', 'profile')),
    memory_key TEXT NOT NULL,
    memory_value TEXT NOT NULL,
    confidence REAL NOT NULL DEFAULT 1.0 CHECK (confidence >= 0.0 AND confidence <= 1.0),
    is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
    last_accessed_at INTEGER,
    expires_at INTEGER,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL
);

-- 9. Memory Embeddings
CREATE TABLE memory_embeddings (
    memory_id TEXT PRIMARY KEY REFERENCES user_context_memory(id) ON DELETE CASCADE,
    model_name TEXT NOT NULL,
    dimensions INTEGER NOT NULL CHECK (dimensions > 0),
    embedding_blob BLOB NOT NULL,
    created_at INTEGER NOT NULL
);

-- 10. Action Dependencies
CREATE TABLE action_dependencies (
    parent_action_id TEXT NOT NULL REFERENCES core_ai_actions(id) ON DELETE CASCADE,
    child_action_id TEXT NOT NULL REFERENCES core_ai_actions(id) ON DELETE CASCADE,
    dependency_type TEXT NOT NULL DEFAULT 'blocking' CHECK (dependency_type IN ('blocking', 'non_blocking', 'conditional')),
    created_at INTEGER NOT NULL,
    PRIMARY KEY (parent_action_id, child_action_id),
    CHECK (parent_action_id != child_action_id)
);

-- 11. Intent Registry
CREATE TABLE intent_registry (
    intent_name TEXT PRIMARY KEY,
    primary_domain TEXT NOT NULL CHECK (primary_domain IN ('FINANCE', 'TASKS', 'SCHEDULE', 'REMINDERS')),
    required_fields TEXT NOT NULL,
    optional_fields TEXT NOT NULL DEFAULT '[]',
    version INTEGER NOT NULL DEFAULT 1,
    requires_validation INTEGER NOT NULL DEFAULT 1 CHECK (requires_validation IN (0, 1)),
    description TEXT
);
```

---

## 11. Accurate Android Background Execution, Recovery & Retry Architecture

### 11.1 Accurate Android Operational Realities

Android does not guarantee uniform process lifecycles across device manufacturers (Samsung OneUI, Xiaomi HyperOS, Realme UI/ColorOS, AOSP). The system handles the 5 core operational states as follows:

| Operational State | Accurate Android System Behavior | LatentSpace Architectural Handling |
| :--- | :--- | :--- |
| **1. Leaving the Chat Screen** | App remains in foreground. Execution continues independently of the chat UI. | AI inference continues uninterrupted on the background worker thread. Events are committed to `ai_action_events` in real time. |
| **2. Switching Apps** | App moves to background. Background CPU scheduling, power throttling, and memory retention vary significantly by Android version, OEM battery policies, and system load. | Execution may continue while Android allows it, or may be throttled or suspended by the OS. |
| **3. Removing App from Recents** | **Varies by device and system configuration.** Depending on Android version and OEM customization, the process may be terminated immediately, allowed brief cleanup, or delayed. | **Cannot be treated as guaranteed.** LatentSpace treats swiping from Recents as potential process termination and relies on SQLite checkpoints for safe recovery. |
| **4. Process Termination (LMK)** | Under memory pressure or OEM background restrictions, Android may terminate the process without notice. Model weights are dropped from RAM. | Unfinished work is halted safely. No unconfirmed domain records are corrupted. |
| **5. User Force-Stop** | App process is killed; automatic execution and scheduled jobs stop until the user explicitly launches the app again. | Automatic execution is not expected; recovery begins upon the next user launch. |

> **No Uninterrupted Inference Promises:** LatentSpace **never promises uninterrupted local model inference after process termination**. Instead, LatentSpace guarantees **safe, deterministic task recovery** via persistent SQLite checkpoints.

### 11.2 Startup Recovery Protocol (Implemented)
1. `main()` calls `RecoveryService.recoverInterruptedTasks()` after opening the database and before `runApp`; failures are logged without blocking startup.
2. Tasks in `queued`, `running`, or `waiting_permission` are transitioned to `interrupted` inside a Drift transaction, only if still active.
3. A `TASK_INTERRUPTED` event is appended to `agent_events` under the current `attempt_count` with the next sequence number.
4. Interrupted tasks are classified as retryable and surfaced in History and Today's
   Focus, but there is no user-facing retry action yet (future enhancement; see
   `C4_UNIFIED_ASSISTANT.md` §14). The recovery pass is idempotent.

### 11.3 Strengthened Retry & Idempotency Architecture
- **In-Place Retry:** The task retains its original `id`. `core_ai_actions.attempt_count` is incremented.
- **Partitioned Event Logging:** New events in `ai_action_events` are tagged with `attempt_number = :attempt_count`. The full audit history of previous attempts is preserved.
- **Supersede Previous Proposals (Never Delete):** Outdated proposals in `pending_validation_records` from earlier attempts are marked `status = 'superseded'` (never deleted) so History preserves all prior AI drafts. Only proposals from the latest valid attempt (`attempt_number = core_ai_actions.attempt_count AND status = 'pending'`) can be presented for approval, preventing cross-attempt mixing.
- **No 12th Table Needed:** An `ai_action_attempts` table is evaluated as unnecessary; `attempt_count` in `core_ai_actions` plus `attempt_number` in `ai_action_events` and `pending_validation_records` provides complete attempt partitioning without relational join overhead.
- **Zero Domain Duplication:** Interrupted or retried tasks never touch operational domain tables because domain writes occur solely upon human confirmation within an atomic SQLite transaction.

---

## 12. User Interface Architecture & Navigation

**Implemented today:** a responsive shell with four embedded destinations (Home,
Planner, Library, Finances) on both the phone bottom navigation and the tablet
`NavigationRail`, plus a global Assistant overlay triggered from the navigation. Settings
opens from the account action; Task History and Task Detail open as routes.
Planner, Library, and Finances are placeholder views until their domain capabilities
exist.

**C4.1 status:** the Assistant action opens the unified Chat experience for text
conversations and messages. Task understanding, human-readable activity, permissions,
results, generation errors, and cancellation appear in the same conversation, and Agent
Tasks are started explicitly from Chat. Task History and Task Detail remain as internal
audit views. Remaining refinements (continue-generation behavior, retention, and
the eventual fate of the legacy screens) are open questions in
[`C4_UNIFIED_ASSISTANT.md`](C4_UNIFIED_ASSISTANT.md).

**Approval and permission UI location:** understanding review is rendered by
`UnderstandingReviewCard`
(`lib/features/agent/widgets/understanding_review_card.dart`) inside `AssistantOverlay`
(`lib/features/shell/widgets/assistant_overlay.dart`). Tool execution permission requests
are rendered by `PermissionPromptCard`
(`lib/features/shell/widgets/permission_prompt_card.dart`). Neither is a separate page.
`TaskHistoryPage` and `TaskDetailPage` (`lib/features/history/pages/`) are the Agent Task
audit routes.

---

## 13. Security, Privacy & Permission Handling

### 13.1 Current Implementation (C2/C3/C4.1)

- AI-proposed actions require understanding approval; tool execution is separately
  governed by the permission policy. Understanding approval grants no tool permissions.
- The persisted Permission Prompt Mode selects the tool permission policy for each task.
- Ask-for-risky runs `safe` and `change` tools automatically and prompts for destructive, sensitive, and
  external tools. Only internet access can be allowed for a whole request.
- Auto (`never_ask`) runs every risk level without prompts; it does not block a tool
  just because of its risk level.
- Explicit denial always blocks the action, and configured hard blocks still apply in
  every mode.
- The agent cannot grant itself permission.
- Tool arguments, tool availability, and existing safety checks remain enforced in every
  mode.

### 13.2 Permission Prompt Mode (Implemented)

Settings exposes a two-option **Permission preset** backed by the persisted
Permission Prompt Mode:

1. **Ask Before Sensitive Operations** (default)
   - Work inside LatentSpace runs automatically: `safe` tools read, `change` tools add
     or edit.
   - Ask before `destructive` tools: deleting anything, or changing files in a
     workspace. Each call is asked, and a delete prompt names the item.
   - Ask before `external` tools go online. `Allow for this request` covers internet
     access until the task ends.
   - `sensitive` tools require approval on every call.

2. **Auto** (`never_ask`)
   - Do not show action permission prompts; every risk level runs automatically.
   - Do not block a tool only because of its risk level.
   - Validation, tool availability, explicit denial, configured hard blocks,
     cancellation, audit records, and error handling still apply.

---

## 14. Application Awareness & Navigation (M7-T7)

The agent is designed to be **application-aware**, moving beyond simple chat to
become a proactive assistant within the LatentSpace environment.

### 14.1 Application Knowledge Catalog

The agent has access to a static `ApplicationKnowledge` catalog that describes:
- **Navigation Destinations:** All user-facing pages and their purposes.
- **Data Models:** The structure of user data (Notes, Events, etc.).
- **Capabilities:** What the assistant can and cannot do.

### 14.2 Context Awareness

The `AgentPromptBuilder` provides the agent with dynamic awareness of the app's
live state:
- **Current Page:** The page the user is currently viewing.
- **Library State:** A summary of items in the user's libraries (e.g., "3 notes",
  "1 upcoming event").

### 14.3 Narrow Navigation (AppNavigationGateway)

The `AppNavigationGateway` provides a safe, narrow interface for the agent to
navigate the application. The `open_app_destination` tool allows the agent to:
- Move between top-level destinations (Home, Notes, Calendar, etc.).
- Navigate based on user intent (e.g., "Go to my notes").
- Validate destinations against the `AppDestination` enum.

### 14.4 Consistent Microcopy

Terminological consistency is enforced through shared microcopy, ensuring that
the agent and the UI use the same names for concepts (e.g., "Notes" vs "Files",
"Assistant" vs "Bot").
**Allow for this request**, and **Don't allow**. `Allow for this request` is offered
only for internet access. A task-level permission must not become a permanent or workspace-wide
permission.

Both settings must respect these rules:

- The agent cannot change its own permission settings.
- The agent cannot grant itself permission.
- Understanding approval grants no tool permissions; the assistant selects tools and the
  application evaluates each call.
- Tool arguments must still be validated.
- Tool availability must still be checked.
- Operating-system permissions must still be respected.
- Actions blocked by system safety rules must never execute.
- Disabling permission prompts must not disable security checks.
- The model must not decide its own action risk classification. Use trusted tool metadata
  and policy.

**Implemented mapping (verified 2026-12-17):** the user-facing presets are "Ask before
sensitive operations" (default) and "Auto", persisted as `ask_destructive` and
`never_ask`. The former `ask_every_time` value reads as the default. `ask_destructive` auto-approves `safe` and
`change` tools and lets one approval cover internet access for a request; `never_ask` auto-approves every risk level and
shows no prompts. Every mode keeps argument validation, tool availability filtering,
explicit denial, hard blocks, cancellation, audit records, and structured error handling.

### 13.3 Other Security Controls

- **Database Encryption (planned, not implemented):** intended transparent local encryption via SQLCipher with keys secured in the Android Keystore.
- **Biometric Gate (planned, not implemented):** intended optional fingerprint/face unlock before viewing sensitive areas such as Finance.
- **Zero Remote Telemetry (implemented direction):** no cloud inference or telemetry is implemented; local inference and user data stay in the private application sandbox (`/data/user/0/com.latentspace.app/files/`).

---

## 14. Architectural Decisions & Rationale

> **Status note:** Decisions 1–5 describe the legacy/proposed extraction and domain
> design. They are not implemented and do not represent the approved product identity.
> Decision 6 is the approved C4.1 direction.

1. **Exact 11-Table Normalized SQLite Schema (Legacy Proposed):** Fully unifies the Application Architecture and Database Design specifications, preventing entity collisions or divergent nomenclature.
2. **Dedicated Staging Table (`pending_validation_records`) (Legacy Proposed):** Enables domain-specific filtering, partial approvals across multi-intent queries, and explicit per-record editing prior to domain commits.
3. **Unified AI Result Review and Approval (Legacy Proposed):** User approves the complete task result as an all-or-nothing unit, ensuring consistent atomic commits across all proposed records.
4. **In-Place Retry Architecture with Attempt Counting (Legacy Proposed):** Retaining task identity across retries prevents duplicate task entries in the History view while maintaining the full historical failure timeline in `ai_action_events`.
5. **Standardized Integer Minor Currency Units (Legacy Proposed):** Stores monetary figures in minor units (`amount_minor`) alongside ISO 4217 currency codes, preventing precision drift in accounting ledgers.
6. **Unified Assistant with Internal Agent Tasks (C4.1):** Chat and task execution share one user-facing conversation; Agent Tasks remain internal execution and audit records.

---

## 15. Phase C4.1 Unified Assistant (Implemented First Release)

The C4.1 direction and its current status are documented in detail in
[`C4_UNIFIED_ASSISTANT.md`](C4_UNIFIED_ASSISTANT.md). In summary:

- One unified Chat interface; Chat and Agent Tasks are not separate products.
- Agent Tasks remain internal execution and audit records.
- General-purpose assistant agent; no coding-workspace requirement in the target.
- Separate Conversation Manager, Agent Coordinator, Shared Inference Coordinator, and
  Tool Execution System.
- Approval-oriented tool permissions and human-readable activity derived from structured
  events.
- Configurable Permission Prompt Mode (default: **Ask Only for Destructive Actions**),
  with non-bypassable validation, tool availability, authorization, and safety rules —
  **implemented** (Settings shows it as a permission preset).
- Conversation tables and a nullable Agent Task link (migration 3 → 4) — **implemented**.
- Systemwide soft delete and retention policy — **partial**: `deleted_at` columns and
  conversation soft delete/restore exist; retention and full policy are pending.
- The first Chat release excludes attachments, voice input and output, voice commands,
  AI memory implementation, cloud AI inference, and direct Chat tool execution outside
  the Agent Coordinator.

The first C4.1 text Chat release is implemented. This document was reconciled with it on
2026-12-15; it does not describe the General Agent Foundation (M1) as existing.
