# LatentSpace Application Architecture & Technical Specification

**Version:** 1.3.0  
**Status:** Approved Architectural Specification (Reconciled with Database Design v2.3.0)  
**Target Platform:** Android (ARM64-v8a) — Primary: Xiaomi Pad 8 (Snapdragon 8s Gen 4), Baseline: Realme RMX3085 (Helio G95)  
**Framework:** Flutter (Dart 3.x) with Riverpod (3.x) State Management  
**Inference Engine:** On-device LiteRT-LM (Gemma 4 E2B IT) via Android Platform Channels  
**Local Database:** Embedded SQLite 3.x with WAL Mode (11 Normalized Tables)  

---

## 1. Executive Overview & System Goals

**LatentSpace** is an offline-first mobile personal and financial assistant designed to run entirely on-device without external cloud dependencies. Its primary purpose is to simplify daily personal administration by allowing users to manage tasks, schedules, reminders, and expenses through natural language.

The application integrates on-device artificial intelligence (Google Gemma 4 E2B IT via LiteRT-LM) to interpret multimodal inputs—typed text, speech-to-text audio, and receipt camera images—and extract structured operational records.

### Core Architectural Tenets

1. **Strictly Offline-First & Private:** All inference, natural language processing, database transactions, and OCR operate locally. User financial and personal data never leaves the device.
2. **AI Result Review and Approval:** The AI assistant is an *extractor and drafter*, never an autonomous mutator. Instead of presenting raw database records, the AI prepares a comprehensive **AI Review Report** explaining what it understood, its detected values, intended actions, and warnings. The user reviews the complete report, can modify any detail, and decides whether to approve or reject the entire result. **Approval applies to the complete AI task result as an all-or-nothing unit.** Nothing is committed to operational domain tables prior to approval.
3. **Atomic Multi-Record Database Commits:** When the user approves an AI Review Report containing multiple records, all domain insertions, foreign-key associations, and validation status updates execute within a single atomic SQLite transaction (`BEGIN IMMEDIATE TRANSACTION` ... `COMMIT`).
4. **Decoupled Task Execution from Chat UI:** AI tasks execute independently of the conversation screen. A user may dispatch a task, navigate to Finance or another app, and return later; the task state in `core_ai_actions` and activity logs in `ai_action_events` remain intact.
5. **Multilingual & Code-Switching Fluency:** Seamless handling of English, Tagalog, and colloquial Taglish (e.g. mixed verb prefixes, Philippine Peso currency idioms, and localized time expressions).
6. **Feature-Based Modular Architecture:** Strict decoupling between UI components, Riverpod business logic, domain repositories, and the underlying native inference engine.
7. **Predictable Resource Footprint:** Adherence to physical hardware boundaries (Snapdragon 8s Gen 4 and Helio G95), dynamic RAM inspection, and zero memory leaks.

---

## 2. Current Implementation Status vs. Proposed Architecture

To preserve working functionality and prevent duplicate or conflicting implementations, the architecture explicitly distinguishes what is currently implemented in code from what is proposed:

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                          CURRENT IMPLEMENTATION                             │
├─────────────────────────────────────────────────────────────────────────────┤
│ • Base Flutter App (LatentSpaceApp, ProviderScope, AppTheme, AppConstants)   │
│ • LiteRT-LM Native Runtime Bridge (InferenceEngine, LiteRtEngine)           │
│ • Android Native Kotlin Handler (InferenceChannelHandler, background worker)│
│ • Android Storage Access Framework Importer (ModelImportChannelHandler)      │
│ • Dart Model Management (ModelFileManager, ModelDescriptor with canonical ID│
│   and value equality)                                                       │
│ • Temporary AI Runtime Test Screen (AiRuntimeTestPage, Controller, State)   │
└─────────────────────────────────────────────────────────────────────────────┘
                                      │
                                      ▼ (To be integrated into)
┌─────────────────────────────────────────────────────────────────────────────┐
│                           PROPOSED ARCHITECTURE                             │
├─────────────────────────────────────────────────────────────────────────────┤
│ • Feature-Based Modules: Dashboard, Tasks, Schedule, Reminders, Finance    │
│ • Assistant Feature: Conversational UI, Token Streaming, Review Cards       │
│ • Profile & History Feature: Dedicated task activity audit ledger           │
│ • Extraction Pipeline: Generative Information Extraction (GIE) Engine       │
│ • Multimodal Inputs: On-device Speech-to-Text (STT) & Receipt OCR Engine   │
│ • AI Result Review and Approval Engine (`pending_validation_records`)       │
│ • Local SQLite Database: 11 Normalized Tables with Foreign Key Constraints  │
│ • Floating Navigation Bar, Center Assistant Action, Expandable Chat Sheet   │
│ • Two-Way Device Calendar Synchronization Engine                            │
│ • Biometric Security & Encrypted Local Storage (SQLCipher)                  │
└─────────────────────────────────────────────────────────────────────────────┘
```

---

## 3. High-Level System Architecture & Layering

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

The codebase is organized by business feature rather than technical type:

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

### Provider Taxonomy & Best Practices

1. **`Notifier` / `AsyncNotifier` (State Controllers):**
   - Used for all mutable feature state (e.g., `TasksNotifier`, `FinanceNotifier`, `AssistantChatNotifier`, `ValidationNotifier`).
   - State classes are strictly immutable and define `copyWith(...)` methods.
2. **`StreamProvider` (Reactive SQLite Queries):**
   - Listens to SQLite table changes (via Drift streams or table notification channels).
   - Automatically updates UI when new records are committed (e.g., `watchPendingValidationsProvider`, `watchMonthlyLedgerProvider`).
3. **`Provider` (Dependency Injection):**
   - Injects repository implementations, database singletons, and inference engine instances.

---

## 6. On-Device AI Assistant & Generative Information Extraction (GIE)

### 6.1 The Role of Gemma 4 E2B IT

LatentSpace uses Google's **Gemma 4 E2B IT** model (executed via LiteRT-LM on Android) as a **structured data parser and classifier**, not an open-ended chatbot. The model's primary duty is Generative Information Extraction (GIE).

### 6.2 Multi-Domain Extraction & Review Report Generation

Every user input is classified into one or more operational intents, allowing a single prompt to generate multiple domain records. If essential information is missing, the AI asks for clarification before presenting a result. When information is sufficient, it generates the structured payload:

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
- Observable milestones are inserted into `ai_action_events` (`sequence_number`, `attempt_number`, `event_type`, `description`, timestamps).
- **No Per-Token Logging:** Tokens emitted over the Flutter `EventChannel` are streamed directly into UI state; they are **never written to disk per token**.
- **No Hidden Chain-of-Thought:** Internal model reasoning is omitted. Only observable progress and final JSON outputs are logged.

---

## 7. Multimodal Input Processing Pipeline

LatentSpace supports three input channels that converge into a unified GIE extraction stream:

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
│                       GIE EXTRACTION ENGINE (LiteRT-LM)                     │
│                        Gemma 4 E2B IT Local Inference                       │
└──────────────────────────────────────┬──────────────────────────────────────┘
                                       │
                                       ▼ Review Report & Staged Proposals
┌─────────────────────────────────────────────────────────────────────────────┐
│             PENDING VALIDATION STORE (`pending_validation_records`)          │
└─────────────────────────────────────────────────────────────────────────────┘
```

---

## 8. AI Result Review and Approval Process & Atomic Transactions

### 8.1 The Review Report Contents

The AI prepares a clear review report explaining what it understood and what it intends to do. It includes:
1. **User's Original Request:** The exact input text, voice transcription, or receipt summary.
2. **Identified Intents:** Goals recognized (e.g. `LOG_EXPENSE`, `CREATE_TASK`).
3. **Detected Values & Information:** Amounts, entities, dates, times, categories.
4. **Selected Categories & Classifications:** Classification justifications.
5. **Actions Intended:** Explicit operations the AI plans to perform.
6. **Proposed Domain Records:** The structured tasks, expenses, events, and reminders.
7. **Uncertain Information & Clarification:** Items where confidence is low or assumptions were made.
8. **Warnings & Attention Items:** Items that may need user attention (e.g. potential duplicates, past dates).

> **Missing Information Policy:** If essential information is missing, the AI **must not silently make important assumptions**. It asks the user for clarification before presenting the report for approval.

### 8.2 Unified 8-Step Workflow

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

### Inviolable Rules:
- **Approval applies to the complete AI task result, not individual records:** Individual proposed records can be edited or removed from the report, but cannot be independently committed.
- **Preservation of Original Report & Edits:** The original request (`raw_user_prompt`), AI review report (`review_report`), original proposed values (`proposed_payload`), and user-modified values (`edited_payload`) are all persisted in SQLite during the approval transaction so History always reflects both what the AI proposed and what the user changed.
- **Atomic Database Commit & Pre-Commit Verification:** Before committing, the transaction verifies the task is awaiting approval (`execution_status = 'completed' AND validation_status = 'pending'`), all proposals belong to the latest attempt and have valid final dispositions (`'approved'`, `'edited_and_approved'`, or `'rejected'` if removed), domain data passes validation, and no proposal has been committed previously. All approved records, user edits, foreign keys, and status updates execute within a single `BEGIN IMMEDIATE TRANSACTION` ... `COMMIT` block.
- **Interrupted Approval Recovery:** If the app closes or the process is killed during approval, SQLite WAL either completes the `COMMIT` (UI shows **Approved** on relaunch; idempotency guards prevent re-commit) or rolls back cleanly (UI keeps task **Awaiting Approval** with zero partial domain writes).

---

## 9. Core Features & Domain Boundaries

### 9.1 Dashboard
- **Responsibility:** Aggregates top-level operational health and daily schedules.
- **Components:** Next 3 scheduled events, urgent tasks, today's spend vs. budget, and the pending validation drawer.

### 9.2 Tasks (`domain_admin_tasks`)
- **Responsibility:** Task tracking, priority ordering, checklist workflows.
- **Fields:** Title, description, due date, completion timestamp (`completed_at`), priority (`low`, `medium`, `high`, `urgent`), status (`todo`, `in_progress`, `completed`, `cancelled`), recurrence rule (RRULE).

### 9.3 Scheduling (`schedule_events`)
- **Responsibility:** Time-blocked calendar events, meetings, and appointments.
- **Fields:** Title, location, start time, end time, is_all_day, recurrence rule, device calendar sync mapping.

### 9.4 Reminders (`reminders`)
- **Responsibility:** Actionable alerts that trigger native Android notifications at a specific time.
- **Fields:** Title, trigger time, notification status, enabled toggle, notification ID, foreign keys to linked tasks or schedule events.

### 9.5 Finance Ledger (`domain_finance_ledger`)
- **Responsibility:** Tracking personal expenses, income, payment accounts, and monthly category budgets.
- **Fields:** Transaction type (`EXPENSE`, `INCOME`, `TRANSFER`), amount stored in integer minor units (`amount_minor`), currency (`PHP`), category, merchant, payment method, receipt image path, notes.

### 9.6 Conversational AI Interface
- **Responsibility:** Chat interface, streamed token rendering, embedded validation cards, audio/camera capture controls.
- **Architecture Note:** Renders `core_ai_actions` as conversational user prompts and their corresponding `pending_validation_records` as interactive confirmation cards.

### 9.7 Profile & Task History
- **Responsibility:** Dedicated administrative audit view accessible via the Profile screen.
- **Features:** Lists all past AI tasks from `core_ai_actions`, detailed chronological timeline of `ai_action_events`, inspection of approved/rejected records, and retry triggers for interrupted tasks.

---

## 10. Local Database Architecture & SQLite Schema Design

LatentSpace uses a local **SQLite** database managed via **Drift** (type-safe Dart ORM) or `sqflite`. The database runs fully offline with foreign key constraints enabled.

### 10.1 Complete 11-Table Inventory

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

### 11.2 Startup Recovery Protocol
1. On fresh process launch, `LatentSpaceApp` queries `core_ai_actions WHERE execution_status = 'running'`.
2. Any matching records are atomically transitioned to `execution_status = 'interrupted'`.
3. An accompanying milestone event `TASK_INTERRUPTED` is logged into `ai_action_events` under the active `attempt_number`.
4. The user is notified on the Dashboard and in History, with the option to retry or discard.

### 11.3 Strengthened Retry & Idempotency Architecture
- **In-Place Retry:** The task retains its original `id`. `core_ai_actions.attempt_count` is incremented.
- **Partitioned Event Logging:** New events in `ai_action_events` are tagged with `attempt_number = :attempt_count`. The full audit history of previous attempts is preserved.
- **Supersede Previous Proposals (Never Delete):** Outdated proposals in `pending_validation_records` from earlier attempts are marked `status = 'superseded'` (never deleted) so History preserves all prior AI drafts. Only proposals from the latest valid attempt (`attempt_number = core_ai_actions.attempt_count AND status = 'pending'`) can be presented for approval, preventing cross-attempt mixing.
- **No 12th Table Needed:** An `ai_action_attempts` table is evaluated as unnecessary; `attempt_count` in `core_ai_actions` plus `attempt_number` in `ai_action_events` and `pending_validation_records` provides complete attempt partitioning without relational join overhead.
- **Zero Domain Duplication:** Interrupted or retried tasks never touch operational domain tables because domain writes occur solely upon human confirmation within an atomic SQLite transaction.

---

## 12. User Interface Architecture & Navigation

- **Floating Navigation Bar:** 4 primary destinations (Home, Tasks, Schedule, Finance) with an elevated circular center button to expand the Assistant.
- **Profile Screen:** Accessible via the top AppBar on the Dashboard; hosts the **History** inspection view (all AI tasks, timelines, and audit logs).

---

## 13. Security, Privacy & Permission Handling

- **Database Encryption:** Transparent local encryption via SQLCipher using keys secured in the Android Keystore.
- **Biometric Gate:** Optional fingerprint/face unlock required before viewing the `Finance` tab.
- **Zero Remote Telemetry:** All inference, audio, and receipt images reside exclusively inside the private application sandbox (`/data/user/0/com.example.latentspace/files/`).

---

## 14. Architectural Decisions & Rationale

1. **Exact 11-Table Normalized SQLite Schema:** Fully unifies the Application Architecture and Database Design specifications, preventing entity collisions or divergent nomenclature.
2. **Dedicated Staging Table (`pending_validation_records`):** Enables domain-specific filtering, partial approvals across multi-intent queries, and explicit per-record editing prior to domain commits.
3. **Unified AI Result Review and Approval:** User approves the complete task result as an all-or-nothing unit, ensuring consistent atomic commits across all proposed records.
4. **In-Place Retry Architecture with Attempt Counting:** Retaining task identity across retries prevents duplicate task entries in the History view while maintaining the full historical failure timeline in `ai_action_events`.
5. **Standardized Integer Minor Currency Units:** Stores monetary figures in minor units (`amount_minor`) alongside ISO 4217 currency codes, preventing precision drift in accounting ledgers.
