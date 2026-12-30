# LatentSpace Database Architecture & Specification

**Version:** 2.5.0
**Status:** Architectural Specification (reconciled 2026-12-15 with the implemented Drift schemaVersion 4 / 10 tables and the proposed long-term domain model)
**Target Engine:** SQLite 3.x (via Drift or typed sqflite on Android)  
**Storage Architecture:** Local-first embedded SQLite with WAL mode (current design); database encryption is planned but not implemented

---

## 1. Purpose and Scope

This document specifies the long-term relational target for **LatentSpace**, an
offline-first, general-purpose personal AI assistant. The approved C4.1 product direction
is one central assistant with one unified Chat interface; the extraction, review, and
domain tables below are proposed long-term design and are not implemented.

The implemented database is the Drift/SQLite schema in `lib/core/database/`
(schemaVersion 4, 10 tables). Sections §1.1 and §1.2 describe it; everything from §2
onward is the proposed long-term domain model unless it is explicitly marked implemented.

The database serves as the single source of truth for:
1. **Asynchronous AI Task Execution (`core_ai_actions`):** Decoupled execution of AI extraction workflows that run independently of the chat UI and survive navigation or transient background pauses.
2. **Granular Activity Auditing (`ai_action_events`):** Observable progress logging for every tool invocation, intent parsing step, and multimodal extraction, cleanly separated by execution attempt (`attempt_number`).
3. **AI Result Review and Approval Staging (`pending_validation_records`):** Individual proposed records attached to a comprehensive AI review report awaiting unified human-in-the-loop (HITL) approval.
4. **Atomic Multi-Record Commit Strategy:** Complete transactional atomicity ensuring all approved proposals and status transitions succeed or fail together.
5. **Normalized Personal Administration Ledgers:** Financial transactions (`domain_finance_ledger`), admin tasks (`domain_admin_tasks`), calendar schedule events (`schedule_events`), and alert reminders (`reminders`).
6. **Context Memory & Optional Embeddings:** Semantic personalization storage (`user_context_memory`, `memory_embeddings`) resilient to model changes.
7. **Task Dependencies & Intent Registry:** Workflows (`action_dependencies`) and system intent schemas (`intent_registry`).
8. **Task History:** An administrative activity inspection feature (implemented as Agent Task history reachable from Home and Settings; distinct from conversational chat history).

### 1.1 Implementation Status (Verified)

This document describes the approved long-term relational target. It is **not** a claim
that every table below is implemented.

- **Implemented database:** Drift/SQLite, `schemaVersion = 4`, 10 tables:
  `workspaces`, `agent_tasks`, `agent_events`, `agent_tool_calls`, `task_artifacts`,
  `file_snapshots`, `local_models`, `app_settings`, `conversations`, and
  `conversation_messages` (`lib/core/database/app_database.dart`).
- **Migration history:** v2 adds `file_snapshots.kind`; v3 adds
  `file_snapshots.creation_order`, backfills it, and creates its insert trigger; v4 adds
  the two conversation tables, `agent_tasks.conversation_id`, and the conversation
  message indexes.
- **Connection:** `latentspace.sqlite` in the application support directory;
  `journal_mode = WAL` and `synchronous = NORMAL` at open; `foreign_keys = ON` and
  `busy_timeout = 5000` before use.
- **Indexes:** `agent_tasks(status)`, `agent_tasks(created_at)`,
  `agent_events(task_id, attempt_number, sequence)`, `agent_tool_calls(task_id)`,
  `file_snapshots(task_id)`, a unique constraint on `workspaces.root_uri`, and the
  conversation message indexes described in §1.2.
- **Access layer:** 8 DAOs, 5 repositories (`WorkspaceRepository`,
  `AgentTaskRepository`, `AgentEventRepository`, `ModelRepository`,
  `SettingsRepository`), and `ConversationManager` over `ConversationDao`.
  `AgentEventRepository` wraps event insertion (sequence assignment and duplicate
  checks) in Drift transactions. `RecoveryService` separately wraps the task-status
  change and its `TASK_INTERRUPTED` event in one transaction.
- **Referential behavior:** `agent_tasks` → `workspaces` and `agent_tasks` →
  `conversations` are `ON DELETE SET NULL`; `agent_events`, `agent_tool_calls`,
  `task_artifacts`, and `file_snapshots` cascade from `agent_tasks`;
  `conversation_messages` cascades from `conversations`.
- **Tool-call audit writes:** `agent_tool_calls` stores the JSON result in
  `result_json`, a safe summary in `error_details`, and the permission decision in
  `approval_state` (`pending` on insert, then `not_required`, `approved`, or `denied`).
  Auto mode records `not_required` for every risk level. Ordinary tool execution failures
  persist structured audit JSON in `result_json`; permission-request failures and
  cancellation write `error_details` but no `result_json`. M1 required no schema change.
- The existing agent tables use hard-delete cascades. Conversation and message rows have
  nullable `deleted_at` columns, but there is no retention mechanism yet.
- The 11-table domain model described later in this document (finance ledger, admin
  tasks, schedule events, reminders, validation staging, memory, intent registry, and so
  on) is **proposed and not implemented**.

#### Schema 10 (implemented)

§1.1 was written for version 4. Version 10 only adds, so no stored row changes:

- `schedule_events.all_day`, `.color`: an all-day event stores calendar dates. `start_at`
  is the UTC midnight of the first day and `end_at` that of the day after the last one, so
  the event stays on its days in every time zone. `color` is an `EventColor` name.
- `todo_lists` and `todo_items.list_id`: a to-do is in one list or none. Deleting a list
  keeps its to-dos.
- `notes.rich_content`, `.pinned_at`: Quill Delta JSON of the same text as `content`, which
  stays the source for search, previews and titles. `NoteDocument` converts it to Markdown
  and back for the assistant and the export.
- `finance_bills`: a plan, never a transaction. `first_due_on` anchors the pattern, so a bill
  of the 31st returns to the 31st after a shorter month; `next_due_on` is the next unpaid
  date. Paying adds the expense and moves the date in one database transaction.
- `finance_goals`: the saved and target amounts of a goal in its own currency. Not part of
  income or expenses.

Bills, goals and to-do lists are soft-deleted and follow the Trash, export, backup and
30-day erase like the other kinds.

### 1.2 Conversation Schema (Implemented in schemaVersion 4)

This section records the conversation schema approved for C4.1 and implemented by
migration **schemaVersion 3 → 4** in `lib/core/database/app_database.dart`,
`tables/conversations_table.dart`, and `tables/conversation_messages_table.dart`.

#### `conversations`

| Column | Type | Constraints / Notes |
| :--- | :--- | :--- |
| `id` | `TEXT` | Primary key (UUID). |
| `title` | `TEXT` | Nullable; user-editable. |
| `created_at` | `INTEGER` | UTC epoch milliseconds, not null. |
| `updated_at` | `INTEGER` | UTC epoch milliseconds, not null. |
| `deleted_at` | `INTEGER` | Nullable; soft-delete marker. |

#### `conversation_messages`

| Column | Type | Constraints / Notes |
| :--- | :--- | :--- |
| `id` | `TEXT` | Primary key (UUID). |
| `conversation_id` | `TEXT` | Required foreign key; references `conversations(id)`. |
| `sequence` | `INTEGER` | Not null; ordering within a conversation. |
| `role` | `TEXT` | Not null; `user` or `assistant`. |
| `content` | `TEXT` | Not null; partial content preserved for cancelled/failed assistant messages. |
| `status` | `TEXT` | Not null; `generating`, `completed`, `cancelled`, or `failed`. |
| `created_at` | `INTEGER` | UTC epoch milliseconds, not null. |
| `completed_at` | `INTEGER` | Nullable; completion timestamp. |
| `deleted_at` | `INTEGER` | Nullable; soft-delete marker. |

Required indexes:

- `idx_conversation_messages_conversation_id` on `(conversation_id)`.
- `idx_conversation_messages_conversation_sequence` — **unique composite index** on
  `(conversation_id, sequence)`.
- `idx_conversation_messages_created_at` on `(created_at)`.

The unique composite index on `(conversation_id, sequence)` enforces message ordering and
prevents duplicate sequence numbers within the same conversation. All three indexes are
created by `_createConversationIndexes()` both on database creation and during the
version 3 → 4 upgrade.

#### Optional Proposed Extensions

The following items are useful but are **not** part of the approved C4.1 schema. They
require separate approval before implementation:

- `conversation_messages.error_details` (`TEXT`, nullable) for model/runtime error
  information on failed messages.
- `conversation_messages.updated_at` (`INTEGER`, not null) for modification tracking
  beyond `created_at` and `completed_at`.
- Additional non-required indexes, such as `(conversation_id, status)` or `(deleted_at)`
  on `conversation_messages`, and `(updated_at DESC)` or `(deleted_at, updated_at)` on
  `conversations`.

#### Agent Task link

- Add nullable `conversation_id TEXT` to `agent_tasks`, referencing `conversations(id)`
  with `ON DELETE SET NULL`. **Implemented in schemaVersion 4.**
- Deleting a conversation must not delete Agent Tasks or their audit records.

#### Message lifecycle

- User messages are saved as `completed`.
- Assistant messages are created as `generating` before inference.
- Partial assistant content is preserved when generation fails or is cancelled; the
  message becomes `failed` or `cancelled`.
- Only `completed` messages are included in normal AI context.
- Streaming updates are buffered or throttled rather than written per token.

#### Migration

- Add `conversations` and `conversation_messages`.
- Add nullable `agent_tasks.conversation_id`.
- Preserve all existing Agent Tasks.
- Do not rewrite or discard existing audit history.

### 1.3 Systemwide Soft Delete and Retention (Approved Policy)

- Soft delete is the default for user-created records.
- Deleted records remain recoverable during the retention period.
- Hard delete happens only after the retention period expires.
- Related records must remain consistent during retention.
- Users can restore records before permanent deletion.
- Retention durations are not yet decided.

This policy applies to conversations, messages, Agent Tasks, audit records, notes,
schedules, finance records, AI memories, files, and other user-created information. The
existing hard-delete cascades listed in §1.1 conflict with this policy and must be
reconciled in a later approved implementation phase. No source code is changed by this
document.

**Current implementation (verified 2026-12-15):** `conversations` and
`conversation_messages` have nullable `deleted_at` columns. `ConversationManager`
soft-deletes and restores conversations; message soft deletion exists only at the
`ConversationDao` level and is not exposed in the UI. Agent tables still use hard-delete
cascades, and retention durations are undecided.

---

## 2. Database Design Principles

> **Status note:** Principles 3–5 describe the proposed extraction, review-report, and
> staging workflow. They are not implemented and are not the C4.1 unified Chat design.

1. **Strict Offline Autonomy:** The database requires zero remote database servers, network coordination, or cloud APIs.
2. **Decoupled AI Execution from Chat UI:** AI tasks are tracked via explicit persistent entities in SQLite. A user may dispatch a task, navigate to Finance or another app, and return later; the task state and activity log remain intact.
3. **Unified AI Result Review and Approval:** The AI prepares a complete, human-readable review report explaining what it understood and what it intends to do. **Approval applies to the complete AI task result, not individual records.** Individual records can be edited or removed from the report prior to confirmation, but are never committed piecemeal.
4. **Atomic SQLite Transactions:** When the user approves a review report, all resulting domain records are committed, foreign keys linked, and task validation statuses updated within a single atomic SQLite transaction (`BEGIN IMMEDIATE TRANSACTION` ... `COMMIT`). If any step fails, the entire transaction rolls back cleanly.
5. **Dedicated Staging Table for Proposed Records:** Individual proposed domain mutations are stored in `pending_validation_records` linked to `core_ai_actions`. This allows granular, per-record editing, domain-specific indexing, and complete auditability without polluting operational tables with unconfirmed drafts.
6. **Integer Minor Currency Units:** All monetary values are stored as 64-bit integers in minor units (e.g., centavos/cents: ₱100.50 is stored as `10050`) alongside ISO-4217 currency codes, eliminating floating-point rounding errors.
7. **UTC Epoch Millisecond Timestamps:** All dates and times are stored as 64-bit integer Unix epoch milliseconds (`INTEGER`), providing monotonic, time-zone-independent sorting and simple range indexing.
8. **Relational Integrity with Cascades:** Strict foreign key enforcement (`PRAGMA foreign_keys = ON;`) with explicit cascade boundaries to prevent orphaned logs while strictly protecting user financial and administrative ledgers.

---

## 3. Entity-Relationship Model (Mermaid ERD)

```mermaid
erDiagram
    core_ai_actions ||--o{ ai_action_events : "logs activity"
    core_ai_actions ||--o{ pending_validation_records : "proposes"
    core_ai_actions ||--o{ action_dependencies : "parent/child"

    pending_validation_records ||--o| domain_finance_ledger : "commits to"
    pending_validation_records ||--o| domain_admin_tasks : "commits to"
    pending_validation_records ||--o| schedule_events : "commits to"
    pending_validation_records ||--o| reminders : "commits to"

    core_ai_actions ||--o{ domain_finance_ledger : "originates"
    core_ai_actions ||--o{ domain_admin_tasks : "originates"
    core_ai_actions ||--o{ schedule_events : "originates"
    core_ai_actions ||--o{ reminders : "originates"

    domain_admin_tasks ||--o{ reminders : "triggers"
    schedule_events ||--o{ reminders : "alerts"

    user_context_memory ||--o| memory_embeddings : "vectorizes"
    intent_registry ||--o{ core_ai_actions : "classifies"

    core_ai_actions {
        TEXT id PK
        TEXT input_type
        TEXT raw_user_prompt
        TEXT target_domains
        TEXT execution_status
        TEXT validation_status
        INTEGER attempt_count
        TEXT review_report
        INTEGER started_at
        INTEGER completed_at
    }

    ai_action_events {
        TEXT id PK
        TEXT action_id FK
        INTEGER sequence_number
        INTEGER attempt_number
        TEXT event_type
        TEXT status
        TEXT description
        INTEGER started_at
        INTEGER completed_at
    }

    pending_validation_records {
        TEXT id PK
        TEXT action_id FK
        INTEGER attempt_number
        TEXT target_domain
        TEXT proposed_payload
        TEXT edited_payload
        TEXT status
        TEXT committed_domain_id
    }

    domain_finance_ledger {
        TEXT id PK
        TEXT action_id FK
        TEXT pending_record_id FK
        TEXT transaction_type
        INTEGER amount_minor
        TEXT currency
        TEXT category
        INTEGER transaction_timestamp
    }

    domain_admin_tasks {
        TEXT id PK
        TEXT action_id FK
        TEXT pending_record_id FK
        TEXT title
        INTEGER due_date
        INTEGER completed_at
        TEXT status
    }

    schedule_events {
        TEXT id PK
        TEXT action_id FK
        TEXT pending_record_id FK
        TEXT title
        INTEGER start_time
        INTEGER end_time
        TEXT sync_status
    }

    reminders {
        TEXT id PK
        TEXT action_id FK
        TEXT pending_record_id FK
        TEXT task_id FK
        TEXT event_id FK
        TEXT title
        INTEGER trigger_time
        TEXT notification_status
    }

    user_context_memory {
        TEXT id PK
        TEXT memory_type
        TEXT memory_key
        TEXT memory_value
        INTEGER is_active
    }

    memory_embeddings {
        TEXT memory_id PK,FK
        TEXT model_name
        INTEGER dimensions
        BLOB embedding_blob
    }

    action_dependencies {
        TEXT parent_action_id PK,FK
        TEXT child_action_id PK,FK
        TEXT dependency_type
    }

    intent_registry {
        TEXT intent_name PK
        TEXT primary_domain
        INTEGER requires_validation
    }
```

---

## 4. Proposed Long-Term Domain Schema Specifications (Not Implemented)

The proposed long-term domain schema comprises exactly **11 normalized tables**. This is
not the implemented schema; see §1.1 for the 10 implemented tables.

### 4.1 Table 1: `core_ai_actions`
Stores every top-level AI administrative or extraction task initiated by the user. It anchors task progress, execution attempts, the comprehensive AI review report, and the History screen.

```sql
CREATE TABLE core_ai_actions (
    id TEXT PRIMARY KEY,                           -- UUID v4
    input_type TEXT NOT NULL                       -- 'TEXT', 'VOICE', 'RECEIPT_IMAGE'
        CHECK (input_type IN ('TEXT', 'VOICE', 'RECEIPT_IMAGE')),
    media_path TEXT,                               -- Local path to audio recording or receipt image
    raw_user_prompt TEXT NOT NULL,                 -- Original user message or raw transcribed text
    normalized_prompt TEXT,                        -- Taglish/currency normalized input for LLM context
    
    -- Multi-Domain Support: JSON array of target domains (e.g., '["FINANCE", "REMINDERS"]')
    target_domains TEXT NOT NULL DEFAULT '[]',
    primary_intent TEXT,                           -- Primary classification from intent_registry
    
    -- Two-Phase Lifecycle Separation: Execution vs. Validation
    execution_status TEXT NOT NULL DEFAULT 'pending'
        CHECK (execution_status IN ('pending', 'running', 'completed', 'failed', 'interrupted', 'cancelled')),
    validation_status TEXT NOT NULL DEFAULT 'pending'
        CHECK (validation_status IN ('not_required', 'pending', 'approved', 'rejected', 'edited_and_approved')),
        
    -- Execution Retry & Attempt Tracking
    attempt_count INTEGER NOT NULL DEFAULT 1       -- Incremented on retry; links to ai_action_events.attempt_number
        CHECK (attempt_count > 0),
    error_details TEXT,                            -- Diagnostic error code/message if execution failed
    
    -- AI Review Report Payload
    -- Structured JSON storing: original request, identified intents, detected values,
    -- intended actions, proposed records summary, uncertain info, warnings, and clarification notes
    review_report TEXT,
    
    -- Execution Timestamps (Epoch Milliseconds)
    created_at INTEGER NOT NULL,                   -- Task submission time
    started_at INTEGER,                            -- Time background worker began inference
    completed_at INTEGER,                          -- Time inference & JSON parsing completed
    validated_at INTEGER                           -- Time user approved/rejected the staging
);

CREATE INDEX idx_ai_actions_exec_status_created ON core_ai_actions(execution_status, created_at DESC);
CREATE INDEX idx_ai_actions_val_status ON core_ai_actions(validation_status) WHERE validation_status = 'pending';
CREATE INDEX idx_ai_actions_created ON core_ai_actions(created_at DESC);
```

---

### 4.2 Table 2: `ai_action_events`
Stores granular, observable progress events and tool executions performed during an AI task. Powers real-time UI status messages and allows complete reconstruction of the activity log in the History view, cleanly partitioned by `attempt_number`.

```sql
CREATE TABLE ai_action_events (
    id TEXT PRIMARY KEY,                           -- UUID v4
    action_id TEXT NOT NULL REFERENCES core_ai_actions(id) ON DELETE CASCADE,
    sequence_number INTEGER NOT NULL,              -- 1, 2, 3... guarantees monotonic chronological event order
    attempt_number INTEGER NOT NULL DEFAULT 1,     -- 1, 2, 3... distinguishes events across execution retries
        CHECK (attempt_number > 0),
    event_type TEXT NOT NULL                       -- Standardized observable milestone
        CHECK (event_type IN (
            'REQUEST_RECEIVED',
            'AUDIO_TRANSCRIBING_STARTED',
            'AUDIO_TRANSCRIBING_COMPLETED',
            'IMAGE_OCR_STARTED',
            'IMAGE_OCR_COMPLETED',
            'TAGLISH_NORMALIZING_STARTED',
            'TAGLISH_NORMALIZING_COMPLETED',
            'INTENT_EXTRACTION_STARTED',
            'INTENT_EXTRACTION_COMPLETED',
            'STRUCTURED_OUTPUT_GENERATED',
            'OUTPUT_VALIDATION_COMPLETED',
            'REVIEW_REPORT_PREPARED',
            'TASK_INTERRUPTED',
            'TASK_RETRY_INITIATED',
            'TASK_FAILED',
            'TASK_CANCELLED',
            'TASK_COMPLETED'
        )),
    description TEXT NOT NULL,                     -- User-facing description (e.g., "Extracted ₱350 Grab expense")
    status TEXT NOT NULL DEFAULT 'running'
        CHECK (status IN ('running', 'success', 'failed', 'cancelled')),
    started_at INTEGER NOT NULL,                   -- Event start epoch ms
    completed_at INTEGER,                          -- Event completion epoch ms
    error_details TEXT,                            -- Diagnostic error if event failed
    metadata TEXT                                  -- Structured JSON context (tokens count, OCR lines, etc.)
);

CREATE INDEX idx_ai_action_events_action_attempt ON ai_action_events(action_id, attempt_number, sequence_number ASC);
CREATE INDEX idx_ai_action_events_type ON ai_action_events(event_type);
```

#### Guidelines for `ai_action_events`:
- **No Hidden Chain-of-Thought:** Internal LLM reasoning, scratchpad tokens, or model hidden states must never be written to this table.
- **Observable Milestones Only:** Only external, observable milestones (STT completion, OCR text extraction, intent classification, schema validation, staging preparation) are logged.
- **No Per-Token Events:** Token streaming is an in-memory UI event delivered over Flutter `EventChannel`. It is never written to disk per token to avoid I/O thrashing.
- **Attempt Separation:** The `attempt_number` field groups events by attempt without requiring an extra table join.

---

### 4.3 Table 3: `pending_validation_records`
Stores individual AI-proposed domain records awaiting unified **AI Result Review and Approval** before being committed to persistent operational domain tables. Proposals are preserved across retries by linking each record to its `attempt_number` and marking outdated proposals as `superseded`.

```sql
CREATE TABLE pending_validation_records (
    id TEXT PRIMARY KEY,                           -- UUID v4
    action_id TEXT NOT NULL REFERENCES core_ai_actions(id) ON DELETE CASCADE,
    attempt_number INTEGER NOT NULL DEFAULT 1      -- Links proposal to the specific execution attempt
        CHECK (attempt_number > 0),
    target_domain TEXT NOT NULL                    -- Target domain ledger
        CHECK (target_domain IN ('FINANCE', 'TASKS', 'SCHEDULE', 'REMINDERS')),
    proposed_payload TEXT NOT NULL,                -- Exact JSON payload extracted by AI for this domain
    edited_payload TEXT,                           -- JSON payload reflecting user edits (null if unedited)
    confidence_score REAL NOT NULL DEFAULT 1.0     -- 0.0 to 1.0 confidence score
        CHECK (confidence_score >= 0.0 AND confidence_score <= 1.0),
    status TEXT NOT NULL DEFAULT 'pending'         -- Item validation status
        CHECK (status IN ('pending', 'approved', 'rejected', 'edited_and_approved', 'superseded')),
    committed_domain_id TEXT,                      -- Primary key of the inserted row in domain table (null until approved)
    created_at INTEGER NOT NULL,                   -- Staging creation timestamp (Epoch ms)
    resolved_at INTEGER                            -- Timestamp when user confirmed/rejected/superseded (Epoch ms)
);

CREATE INDEX idx_pending_val_action_attempt ON pending_validation_records(action_id, attempt_number, status);
CREATE INDEX idx_pending_val_status ON pending_validation_records(status) WHERE status = 'pending';
CREATE INDEX idx_pending_val_domain ON pending_validation_records(target_domain, status);
```

---

### 4.4 Table 4: `domain_finance_ledger`
Personal financial record of income, expenses, and account transfers.

```sql
CREATE TABLE domain_finance_ledger (
    id TEXT PRIMARY KEY,                           -- UUID v4
    action_id TEXT REFERENCES core_ai_actions(id) ON DELETE SET NULL, -- Traceability link to source AI task
    pending_record_id TEXT REFERENCES pending_validation_records(id) ON DELETE SET NULL, -- Staging link
    transaction_type TEXT NOT NULL                 -- 'EXPENSE', 'INCOME', 'TRANSFER'
        CHECK (transaction_type IN ('EXPENSE', 'INCOME', 'TRANSFER')),
    amount_minor INTEGER NOT NULL                  -- Value in minor units (e.g. 25000 = ₱250.00)
        CHECK (amount_minor > 0),
    currency TEXT NOT NULL DEFAULT 'PHP',          -- ISO-4217 3-letter currency code
    category TEXT NOT NULL,                        -- Primary category (e.g. 'Food', 'Transportation')
    subcategory TEXT,                              -- Optional subcategory (e.g. 'Groceries', 'Ride-hailing')
    merchant TEXT,                                 -- Entity paid or source of income
    payment_method TEXT NOT NULL                   -- 'CASH', 'GCASH', 'MAYA', 'CREDIT_CARD', 'BANK_TRANSFER'
        CHECK (payment_method IN ('CASH', 'GCASH', 'MAYA', 'CREDIT_CARD', 'BANK_TRANSFER')),
    transaction_timestamp INTEGER NOT NULL,        -- Actual date and time transaction occurred
    receipt_image_path TEXT,                       -- Local filesystem path to stored receipt photo
    notes TEXT,                                    -- Additional user or extracted details
    is_deleted INTEGER NOT NULL DEFAULT 0,         -- Soft-delete flag (0 = active, 1 = deleted)
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL
);

CREATE INDEX idx_finance_timestamp ON domain_finance_ledger(transaction_timestamp DESC) WHERE is_deleted = 0;
CREATE INDEX idx_finance_category ON domain_finance_ledger(category, transaction_timestamp DESC) WHERE is_deleted = 0;
CREATE INDEX idx_finance_action_id ON domain_finance_ledger(action_id);
```

---

### 4.5 Table 5: `domain_admin_tasks`
Personal to-do list, project tasks, and operational responsibilities.

```sql
CREATE TABLE domain_admin_tasks (
    id TEXT PRIMARY KEY,                           -- UUID v4
    action_id TEXT REFERENCES core_ai_actions(id) ON DELETE SET NULL, -- Source AI task link
    pending_record_id TEXT REFERENCES pending_validation_records(id) ON DELETE SET NULL, -- Staging link
    title TEXT NOT NULL,                           -- Actionable task summary
    description TEXT,                              -- Detailed task notes or subtasks
    due_date INTEGER,                              -- Due deadline timestamp (Epoch ms); distinct from completed_at
    completed_at INTEGER,                          -- Actual completion timestamp (Epoch ms); null if uncompleted
    status TEXT NOT NULL DEFAULT 'todo'            -- Task state
        CHECK (status IN ('todo', 'in_progress', 'completed', 'cancelled')),
    priority TEXT NOT NULL DEFAULT 'medium'        -- Urgency rating
        CHECK (priority IN ('low', 'medium', 'high', 'urgent')),
    recurrence_rule TEXT,                          -- Optional iCalendar RRULE (e.g., 'FREQ=WEEKLY;BYDAY=MO')
    tags TEXT,                                     -- JSON array of strings (e.g., '["BIR", "Taxes"]')
    is_deleted INTEGER NOT NULL DEFAULT 0,         -- Soft-delete flag
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL
);

CREATE INDEX idx_admin_tasks_due_status ON domain_admin_tasks(due_date ASC, status) WHERE is_deleted = 0;
CREATE INDEX idx_admin_tasks_status ON domain_admin_tasks(status, priority DESC) WHERE is_deleted = 0;
CREATE INDEX idx_admin_tasks_action_id ON domain_admin_tasks(action_id);
```

---

### 4.6 Table 6: `schedule_events`
Time-blocked calendar events and meetings. Integrates with the native Android Calendar Provider.

```sql
CREATE TABLE schedule_events (
    id TEXT PRIMARY KEY,                           -- UUID v4
    action_id TEXT REFERENCES core_ai_actions(id) ON DELETE SET NULL, -- Source AI task link
    pending_record_id TEXT REFERENCES pending_validation_records(id) ON DELETE SET NULL, -- Staging link
    title TEXT NOT NULL,                           -- Event title
    description TEXT,                              -- Meeting agenda / notes
    location TEXT,                                 -- Physical address, room, or meeting URL
    start_time INTEGER NOT NULL,                   -- Event start timestamp (Epoch ms)
    end_time INTEGER NOT NULL                      -- Event end timestamp (Epoch ms)
        CHECK (end_time >= start_time),
    is_all_day INTEGER NOT NULL DEFAULT 0          -- Boolean (0 = timed, 1 = all day)
        CHECK (is_all_day IN (0, 1)),
    recurrence_rule TEXT,                          -- Optional RRULE string
    
    -- Native Android Calendar Synchronization
    device_calendar_event_id INTEGER,              -- Event ID in Android CalendarContract provider
    sync_status TEXT NOT NULL DEFAULT 'local_only' -- Sync state
        CHECK (sync_status IN ('local_only', 'synced', 'dirty', 'sync_failed')),
    last_synced_at INTEGER,                        -- Last successful sync timestamp
    
    is_deleted INTEGER NOT NULL DEFAULT 0,         -- Soft-delete flag
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL
);

CREATE INDEX idx_schedule_events_time ON schedule_events(start_time ASC, end_time ASC) WHERE is_deleted = 0;
CREATE INDEX idx_schedule_events_sync ON schedule_events(sync_status) WHERE sync_status = 'dirty';
CREATE INDEX idx_schedule_events_action_id ON schedule_events(action_id);
```

---

### 4.7 Table 7: `reminders`
Actionable time-based alerts triggering native Android notifications (`AlarmManager` / `WorkManager`). Can exist independently or link to a task/event.

```sql
CREATE TABLE reminders (
    id TEXT PRIMARY KEY,                           -- UUID v4
    action_id TEXT REFERENCES core_ai_actions(id) ON DELETE SET NULL, -- Source AI task link
    pending_record_id TEXT REFERENCES pending_validation_records(id) ON DELETE SET NULL, -- Staging link
    task_id TEXT REFERENCES domain_admin_tasks(id) ON DELETE CASCADE, -- Optional task link
    event_id TEXT REFERENCES schedule_events(id) ON DELETE CASCADE,   -- Optional schedule link
    title TEXT NOT NULL,                           -- Alert notification message
    trigger_time INTEGER NOT NULL,                 -- Timestamp when notification must fire
    notification_status TEXT NOT NULL DEFAULT 'pending'
        CHECK (notification_status IN ('pending', 'scheduled', 'triggered', 'dismissed', 'snoozed')),
    is_enabled INTEGER NOT NULL DEFAULT 1          -- Active toggle (0 = disabled, 1 = active)
        CHECK (is_enabled IN (0, 1)),
    notification_id INTEGER NOT NULL UNIQUE,       -- Integer ID for Android NotificationManager
    snooze_count INTEGER NOT NULL DEFAULT 0,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL
);

CREATE INDEX idx_reminders_trigger_status ON reminders(trigger_time ASC, notification_status) WHERE is_enabled = 1;
CREATE INDEX idx_reminders_task_id ON reminders(task_id);
CREATE INDEX idx_reminders_event_id ON reminders(event_id);
```

---

### 4.8 Table 8: `user_context_memory`
Stores user preferences, recurring routines, and administrative facts learned across conversations to personalize GIE prompting.

```sql
CREATE TABLE user_context_memory (
    id TEXT PRIMARY KEY,                           -- UUID v4
    memory_type TEXT NOT NULL                      -- Category of memory
        CHECK (memory_type IN ('fact', 'preference', 'routine', 'financial_rule', 'profile')),
    memory_key TEXT NOT NULL,                      -- e.g., 'preferred_payment_method', 'home_address'
    memory_value TEXT NOT NULL,                    -- e.g., 'GCash', 'Quezon City'
    confidence REAL NOT NULL DEFAULT 1.0           -- 0.0 to 1.0 confidence score
        CHECK (confidence >= 0.0 AND confidence <= 1.0),
    is_active INTEGER NOT NULL DEFAULT 1           -- 1 = active, 0 = inactive/soft-deleted
        CHECK (is_active IN (0, 1)),
    last_accessed_at INTEGER,                      -- Updated when memory is retrieved for prompt context
    expires_at INTEGER,                            -- Optional expiration timestamp; null if indefinite
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL
);

CREATE INDEX idx_user_memory_key ON user_context_memory(memory_key) WHERE is_active = 1;
CREATE INDEX idx_user_memory_type ON user_context_memory(memory_type) WHERE is_active = 1;
```

---

### 4.9 Table 9: `memory_embeddings`
Stores dense vector embeddings corresponding to `user_context_memory` entries. Decoupled into a dedicated table so that vector model changes do not affect raw memory data.

```sql
CREATE TABLE memory_embeddings (
    memory_id TEXT PRIMARY KEY REFERENCES user_context_memory(id) ON DELETE CASCADE,
    model_name TEXT NOT NULL,                      -- e.g. 'gemma-embedding-256d-v1'
    dimensions INTEGER NOT NULL CHECK (dimensions > 0),
    embedding_blob BLOB NOT NULL,                  -- Raw float32 IEEE-754 binary array (size = dimensions * 4)
    created_at INTEGER NOT NULL
);
```

---

### 4.10 Table 10: `action_dependencies`
Enforces sequential, conditional, or blocking workflows across multiple AI tasks or sub-actions.

```sql
CREATE TABLE action_dependencies (
    parent_action_id TEXT NOT NULL REFERENCES core_ai_actions(id) ON DELETE CASCADE,
    child_action_id TEXT NOT NULL REFERENCES core_ai_actions(id) ON DELETE CASCADE,
    dependency_type TEXT NOT NULL DEFAULT 'blocking'
        CHECK (dependency_type IN ('blocking', 'non_blocking', 'conditional')),
    created_at INTEGER NOT NULL,
    PRIMARY KEY (parent_action_id, child_action_id),
    CHECK (parent_action_id != child_action_id)    -- Self-dependency prevention
);

CREATE INDEX idx_action_dep_child ON action_dependencies(child_action_id);
```

---

### 4.11 Table 11: `intent_registry`
Catalog of supported system intents, required schema fields, and default domain routings.

```sql
CREATE TABLE intent_registry (
    intent_name TEXT PRIMARY KEY,                  -- e.g. 'LOG_EXPENSE', 'CREATE_TASK', 'SCHEDULE_EVENT'
    primary_domain TEXT NOT NULL                   -- 'FINANCE', 'TASKS', 'SCHEDULE', 'REMINDERS'
        CHECK (primary_domain IN ('FINANCE', 'TASKS', 'SCHEDULE', 'REMINDERS')),
    required_fields TEXT NOT NULL,                 -- JSON array of field names: '["amount", "category"]'
    optional_fields TEXT NOT NULL DEFAULT '[]',    -- JSON array of optional field names: '["merchant", "notes"]'
    version INTEGER NOT NULL DEFAULT 1,            -- Schema version for forward-compatibility
    requires_validation INTEGER NOT NULL DEFAULT 1 -- Default approval policy (1 = human review required)
        CHECK (requires_validation IN (0, 1)),
    description TEXT                               -- Human documentation of intent capability
);
```

---

## 5. The AI Result Review and Approval Process

### 5.1 The Review Report Specification

The AI must not present a bare list of raw database mutations. It must prepare a comprehensive **AI Review Report** explaining its interpretation, intent, and proposals before requesting approval.

The report (persisted in `core_ai_actions.review_report`) comprises:
1. **Original Request:** The verbatim user input (text, transcribed voice, or OCR text).
2. **Identified Intents:** High-level goals detected by the model (e.g. `LOG_EXPENSE`, `SET_REMINDER`).
3. **Detected Values & Classifications:** Extracted amounts, entities, merchants, dates, and selected categories.
4. **Intended Actions:** What the AI plans to perform (e.g. *"Log ₱650 expense under Food & Dining; Schedule alert for tomorrow at 9:00 AM"*).
5. **Proposed Records:** Detailed drafts staged in `pending_validation_records`.
6. **Uncertain Information & Clarification:** Items where confidence is low, or where ambiguity was detected (e.g. *"Payment method was not explicitly mentioned; defaulted to CASH based on your routine"*).
7. **Warnings & Attention Items:** Crucial flags for user attention (e.g. *"Potential duplicate: You already logged an expense at Gerry's Grill today"*, or *"Date is in the past"*).

> **Missing Information Policy:** If essential information is completely missing (e.g. an expense stated without any amount), the AI **must not guess or invent data**. It must prompt the user for clarification before generating the review report.

### 5.2 Unified 8-Step Workflow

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

### Inviolable Approval Rules
- **All-or-Nothing Approval:** Approval applies to the **complete AI task result**, not individual records. A user can edit individual proposals or remove an unwanted item from the report, but when they tap **Approve**, the entire validated payload is committed as a single unit.
- **Zero Premature Commits:** Nothing is written to operational domain tables prior to approval.
- **Auditability:** If the user edits values before approval, `pending_validation_records.edited_payload` stores the user's modifications, while `proposed_payload` preserves the original AI draft for complete historical auditing.

---

## 6. Atomic Database Transaction Strategy (Proposed Domain Workflow)

> **Status note:** this section describes the proposed extraction/validation workflow.
> The implemented agent uses Drift transactions in `AgentEventRepository` for event
> insertion (sequence assignment and duplicate checks), and `RecoveryService` wraps the
> task-status change plus its event in one transaction. Attempt counts are tracked on
> `agent_tasks`.

When the user confirms the review report, the application executes a single atomic SQLite transaction. All user edits (`edited_payload`) and final dispositions are persisted in the database within this transaction—never held solely in memory.

### 6.1 Pre-Commit Verification Checklist
Before committing, the transaction verifies:
1. **Task Awaiting Approval:** `core_ai_actions` has `execution_status = 'completed'` and `validation_status = 'pending'`.
2. **Ownership & Attempt Match:** Every processed proposal belongs to `:action_id` and matches the latest valid attempt (`attempt_number = :current_attempt`).
3. **Valid Final Disposition:** Every active proposal in the latest attempt has a resolved final disposition (`'approved'`, `'edited_and_approved'`, or `'rejected'` if removed by the user). No proposal in the latest attempt remains `'pending'`.
4. **Domain Data Validity:** All records intended for saving pass domain validation and SQLite `CHECK` constraints (`amount_minor > 0`, `end_time >= start_time`, non-empty titles).
5. **Single-Commit Guarantee:** Each proposal has `status = 'pending'` and `committed_domain_id IS NULL`.
6. **Complete Relational Links:** All required domain records (`action_id`, `pending_record_id`) and proposal links (`committed_domain_id`, `edited_payload`) are included together.

```sql
BEGIN IMMEDIATE TRANSACTION;

-- Step 1: Task State & Idempotency Guard
-- Ensures task is completed, still pending approval, and prevents concurrent/double-tap commits
UPDATE core_ai_actions 
SET validation_status = :final_task_val_status, -- 'approved' or 'edited_and_approved'
    validated_at = :now
WHERE id = :action_id 
  AND execution_status = 'completed'
  AND validation_status = 'pending';

-- Application checks changes() == 1; if 0, ROLLBACK immediately and abort.

-- Step 2: Insert Approved Domain Records (using edited_payload if modified, else proposed_payload)
INSERT INTO domain_finance_ledger (
    id, action_id, pending_record_id, transaction_type, amount_minor, 
    currency, category, merchant, payment_method, transaction_timestamp, 
    created_at, updated_at
) VALUES (
    :expense_id, :action_id, :pending_rec_1, 'EXPENSE', :final_amount_minor, 
    'PHP', :final_category, 'Gerry''s Grill', 'CASH', :txn_time, 
    :now, :now
);

INSERT INTO reminders (
    id, action_id, pending_record_id, title, trigger_time, 
    notification_status, notification_id, created_at, updated_at
) VALUES (
    :reminder_id, :action_id, :pending_rec_2, :final_title, 
    :trigger_time, 'pending', :notif_id, :now, :now
);

-- Step 3: Persist User Edits, Final Dispositions, and Domain Links Atomically
UPDATE pending_validation_records 
SET status = :item_1_status, -- 'approved' or 'edited_and_approved'
    edited_payload = :item_1_edited_json, -- NULL if unedited
    committed_domain_id = :expense_id,
    resolved_at = :now
WHERE id = :pending_rec_1
  AND action_id = :action_id
  AND attempt_number = :current_attempt
  AND status = 'pending'
  AND committed_domain_id IS NULL;
-- Application checks changes() == 1; if 0, ROLLBACK.

UPDATE pending_validation_records 
SET status = :item_2_status, -- 'approved', 'edited_and_approved', or 'rejected' (if removed)
    edited_payload = :item_2_edited_json,
    committed_domain_id = :reminder_id, -- NULL if rejected/removed
    resolved_at = :now
WHERE id = :pending_rec_2
  AND action_id = :action_id
  AND attempt_number = :current_attempt
  AND status = 'pending'
  AND committed_domain_id IS NULL;
-- Application checks changes() == 1; if 0, ROLLBACK.

-- Step 4: Commit All Changes Atomically
COMMIT;
```

### 6.2 Handling Interrupted Approval Safely
Consider the failure scenario:
1. User taps **Approve**.
2. SQLite begins `BEGIN IMMEDIATE TRANSACTION`.
3. App closes or the OS terminates the process midway.
4. User reopens the app later.

**How SQLite WAL & Idempotency Guards Resolve State:**
- **If `COMMIT` completed before termination:** All domain rows, `pending_validation_records` updates (including `edited_payload` and `committed_domain_id`), and `core_ai_actions.validation_status = 'approved'` are permanently persisted. On relaunch, the UI queries SQLite and displays the task as **Approved**. Any subsequent approval attempt fails the `WHERE validation_status = 'pending'` guard (0 rows updated) and never repeats the commit.
- **If process terminated before `COMMIT`:** SQLite's Write-Ahead Log (WAL) automatically rolls back the uncommitted transaction on next database open. Zero partial domain rows exist, `core_ai_actions.validation_status` remains `'pending'`, and `pending_validation_records` remain `'pending'` with `committed_domain_id IS NULL`. The UI displays the task as **Awaiting Approval**, allowing the user to safely tap Approve again.

---

## 7. Accurate Android Background Execution & Crash Recovery

### 7.1 Nuanced Android Operational Realities

Android does not guarantee uniform process lifecycles across device manufacturers (Samsung OneUI, Xiaomi HyperOS, Realme UI/ColorOS, AOSP) or Android versions. The system handles the 5 core operational states without assuming identical behavior across devices:

| Operational State | Accurate Android System Behavior | LatentSpace Architectural Handling |
| :--- | :--- | :--- |
| **1. Leaving the Chat Screen** | App remains in the foreground. Execution continues independently of the chat UI. | AI inference continues uninterrupted on the background worker thread. Events are committed to `ai_action_events` in real time. |
| **2. Switching Apps** | App moves to background. Background CPU scheduling, power throttling, and memory retention vary significantly by Android version, OEM battery policies, and system load. | Execution may continue while Android allows it, or may be throttled or suspended by the OS. |
| **3. Removing App from Recents** | **Varies by device and system configuration.** Depending on Android version and OEM customization, the process may be terminated immediately, allowed brief cleanup, or delayed. | **Cannot be treated as guaranteed.** LatentSpace treats swiping from Recents as potential process termination and relies on SQLite checkpoints for safe recovery. |
| **4. Process Termination (LMK)** | Under memory pressure or OEM background restrictions, Android may terminate the process without warning. Model weights are dropped from RAM. | Unfinished work is halted safely. No unconfirmed domain records are corrupted. |
| **5. User Force-Stop** | App process is killed; automatic execution and scheduled jobs stop until the user explicitly launches the app again. | Automatic execution is not expected; recovery begins upon the next user launch. |

> **No Uninterrupted Inference Promises:** LatentSpace **never promises uninterrupted local model inference after process termination**. Instead, it guarantees **safe, deterministic task recovery** via persistent SQLite checkpoints.

### 7.2 Startup Recovery Protocol (Implemented)

`main()` calls `RecoveryService.recoverInterruptedTasks()` after opening the database
and before `runApp`; a failure is logged and does not prevent startup
(`lib/main.dart`, `lib/core/services/recovery_service.dart`).

1. The service selects Agent Tasks in `queued`, `running`, or `waiting_permission`.
2. Each task is transitioned to `interrupted` with a diagnostic message and completion
   timestamp, only if it is still active.
3. A `TASK_INTERRUPTED` event is appended to `agent_events` under the current
   `attempt_count` with the next sequence number.
4. Each task is recovered inside a Drift transaction; the pass is idempotent because
   only active tasks are selected.
5. Interrupted tasks are classified as retryable and surfaced in History and Today's
   Focus, but no user-facing retry control exists yet (future enhancement; see
   `C4_UNIFIED_ASSISTANT.md` §14).

The `core_ai_actions`-based variant described by the long-term domain model is not
implemented.

---

## 8. Strengthened Retry & Idempotency Architecture

### 8.1 In-Place Retry with Proposal Preservation

When an interrupted or failed task is retried:
1. **Preserve Identity & History:** The task retains its original `id` in `core_ai_actions`, and all prior events in `ai_action_events` remain untouched.
2. **Increment Attempt Count:** `core_ai_actions.attempt_count` is incremented (`attempt_count = attempt_count + 1`).
3. **Partitioned Event Logging:** All new events in `ai_action_events` are tagged with `attempt_number = :attempt_count`, cleanly separating logs across attempts.
4. **Supersede Previous Proposals (Never Delete):** Any existing `pending_validation_records` from earlier attempts (`attempt_number < :attempt_count` with `status = 'pending'`) are updated to `status = 'superseded'` and `resolved_at = :now`—**never deleted**. This preserves the complete audit trail of earlier AI proposals in History.
5. **Isolate Latest Attempt for Approval:** Only proposals matching `attempt_number = core_ai_actions.attempt_count` and `status = 'pending'` are presented for **AI Result Review and Approval**. Proposals from different attempts can never be accidentally combined.

### 8.2 Evaluation: Is an `ai_action_attempts` Table Needed?

- **Evaluation:** Adding an `ai_action_attempts` table would introduce a 12th table and triple-join indirection (`core_ai_actions` -> `ai_action_attempts` -> `ai_action_events`) for simple history displays.
- **Decision:** **No 12th table is needed.** Storing `attempt_count` on `core_ai_actions` and `attempt_number` on `ai_action_events` achieves complete attempt partitioning and auditing with zero relational overhead.

### 8.3 Idempotency & Duplicate Prevention Matrix

| Risk Scenario | Preventative Mechanism |
| :--- | :--- |
| **User double-taps "Approve" button** | `UPDATE ... WHERE validation_status = 'pending'` ensures only the first tap succeeds; subsequent taps affect 0 rows and return safely. |
| **Repeated retry requests** | A task can only be retried if `execution_status IN ('failed', 'interrupted')`. Retrying a `running` or `completed` task is rejected. |
| **Approval interrupted midway by crash** | The entire commit is enclosed in `BEGIN IMMEDIATE TRANSACTION` ... `COMMIT`. It either completely applies or cleanly rolls back. |
| **Duplicate domain records from retries** | Domain writes occur **only upon human validation**. An interrupted or retried execution never writes to domain tables. |

---

## 9. History Feature Architecture

**Implemented (2026-12-15):** `TaskHistoryPage` is reachable from Home and Settings. It
lists Agent Tasks from `agent_tasks`, and the detail page shows the request and status,
the final result, the activity timeline from `agent_events`, and tool calls from
`agent_tool_calls` (risk and approval state). It is separate from conversation messages.

**Proposed long-term design (not implemented):** the domain-model History described
below would be an administrative activity log of all AI tasks, completely separate from
conversational chat UI bubbles.

- **Data Source:** Queries `core_ai_actions` ordered by `created_at DESC`.
- **Filters:** All | Awaiting Approval | Completed | Failed / Interrupted.
- **Task Detail View:**
  - Displays original prompt, input type, target domains, and attempt count.
  - Displays dual status chips: `[ Execution: Completed ]` and `[ Validation: Pending ]`.
  - Displays the full **AI Review Report** (detected values, intended actions, warnings).
  - Displays chronological timeline reconstructed from `ai_action_events` grouped by `attempt_number`.
  - Displays proposed records from `pending_validation_records` with inline editing and unified approval/rejection controls.

---

## 10. Data Integrity & Foreign Key Cascade Matrix

```sql
PRAGMA foreign_keys = ON;
PRAGMA journal_mode = WAL;
PRAGMA synchronous = NORMAL;
PRAGMA busy_timeout = 5000;
```

| Foreign Key | Parent Table | Child Table | On Delete Rule | Architectural Rationale |
| :--- | :--- | :--- | :--- | :--- |
| `action_id` | `core_ai_actions` | `ai_action_events` | `CASCADE` | Deleting an action purges its granular activity logs. |
| `action_id` | `core_ai_actions` | `pending_validation_records` | `CASCADE` | Deleting an unapproved action purges its staged proposals. |
| `action_id` | `core_ai_actions` | `domain_finance_ledger` | `SET NULL` | Deleting AI history **must never delete real financial records**. |
| `action_id` | `core_ai_actions` | `domain_admin_tasks` | `SET NULL` | Admin tasks remain active even if task history is cleared. |
| `action_id` | `core_ai_actions` | `schedule_events` | `SET NULL` | Calendar events remain intact if history is cleared. |
| `action_id` | `core_ai_actions` | `reminders` | `SET NULL` | Notifications remain active if history is cleared. |
| `pending_record_id` | `pending_validation_records` | `domain_finance_ledger` | `SET NULL` | Preserves auditability without cascade deletes. |
| `task_id` | `domain_admin_tasks` | `reminders` | `CASCADE` | Deleting a task deletes its linked reminder. |
| `event_id` | `schedule_events` | `reminders` | `CASCADE` | Deleting an event deletes its linked reminder. |
| `memory_id` | `user_context_memory`| `memory_embeddings` | `CASCADE` | Deleting a memory cleans up its embedding vector. |
