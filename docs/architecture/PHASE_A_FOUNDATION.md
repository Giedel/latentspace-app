# Phase A — Foundation Implementation Notes

**Status:** Implemented (database and dependency foundation only)
**Date:** 2026-12-01
**Scope:** Drift schema, DAOs, repositories, Riverpod DI, and interrupted-task recovery skeleton.

This document records what Phase A actually implements so it is not confused with the broader target architecture in `APPLICATION_ARCHITECTURE.md` and `DATABASE_DESIGN.md`. At the time Phase A was delivered, model import and LiteRT inference were unchanged. The current Android model installation lifecycle is documented in `AI_RUNTIME_DESIGN.md`.

> **Later evolution (2026-12-15):** this is a historical Phase A record. The current
> database is schemaVersion 4 with 10 tables and 8 DAOs, and startup recovery is now
> invoked from `main()`. See `DATABASE_DESIGN.md` §1.1 for the current schema.

---

## 1. What Was Added

```
lib/core/ai/agent/agent_status.dart          Status/risk/approval constants
lib/core/database/app_database.dart          Drift database, migrations, pragmas
lib/core/database/database_providers.dart    Riverpod DI
lib/core/database/tables/*.dart              Eight Drift tables
lib/core/database/daos/*.dart                Six DAOs
lib/core/database/repositories/*.dart        Five repositories
lib/core/services/recovery_service.dart      Interrupted-task recovery
lib/core/services/service_providers.dart     DI for services
test/core/database/*                         Database and repository tests
test/core/services/recovery_service_test.dart
```

The `InferenceEngine`, `LiteRtEngine`, and native Kotlin handlers were not modified.

## 2. Schema (schemaVersion 1)

| Table | Purpose |
| :--- | :--- |
| `workspaces` | User-approved SAF tree roots (`root_uri` unique). Add/rename/remove via `WorkspaceRepository`. |
| `agent_tasks` | Task request, status, attempt count, validation status, result, timestamps, workspace snapshot. |
| `agent_events` | Observable milestones with per-attempt sequence numbers. |
| `agent_tool_calls` | Tool name, JSON args/result, risk level, approval state. |
| `task_artifacts` | Final outputs (files, diffs, summaries). |
| `file_snapshots` | Backups for file edits to enable later rollback. |
| `local_models` | Additive local model registry (not yet used by the UI). |
| `app_settings` | Key/value preferences. |

Pragmas: `foreign_keys = ON`, `journal_mode = WAL`, `synchronous = NORMAL`, `busy_timeout = 5000`.

## 3. Referential Behavior

- `agent_tasks` → `workspaces`: `ON DELETE SET NULL`. Tasks keep `workspace_label`, so History persists after workspace removal.
- `agent_events`, `agent_tool_calls`, `task_artifacts`, `file_snapshots` → `agent_tasks`: `ON DELETE CASCADE`. Deleting a task removes its related stored data, satisfying the per-task deletion requirement.

## 4. Recovery Skeleton

`RecoveryService.recoverInterruptedTasks()`:

1. Finds tasks in `queued`, `running`, or `waiting_permission`.
2. Marks each `interrupted` with a diagnostic message and completion timestamp.
3. Appends a `TASK_INTERRUPTED` event under the current `attempt_count`.
4. Runs per task inside a Drift transaction; a second pass is idempotent because only active tasks are selected.

It is provided through `recoveryServiceProvider` and is now called from `main()` during app startup (wired in a later phase). A recovery failure is logged without blocking startup.

## 5. Dependency Injection

`appDatabaseProvider` owns the single `AppDatabase` and closes it on disposal. Tests override it with an in-memory database. DAO and repository providers depend on it; services depend on repositories/DAOs. No widget or notifier is wired to the database in Phase A.

## 6. Explicit Non-Goals

Not implemented in Phase A:

- Agent loop, prompt construction, response parsing.
- Tool contracts, registry, execution, permissions, snapshots/rollback.
- Chat, activity timeline, History, Settings UI.
- Foreground service. (Startup recovery invocation was added later in `main()`.)
- Model registry usage by existing model management.
- SQLCipher encryption.

## 7. Extensibility

- New Drift tables/DAOs generate automatically with `build_runner`.
- New tools and inference engines will be added above the existing abstractions in later phases without rewriting this schema.
- `agent_tasks`/`agent_events` already support attempt partitioning and retries.
