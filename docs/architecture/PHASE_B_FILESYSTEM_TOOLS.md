# Phase B — Filesystem Tool Layer

**Status:** Implemented (tool contracts and filesystem tools only)
**Date:** 2026-12-01
**Updated:** 2026-12-03 (symlink-hardening review fixes)
**Scope:** Sandboxed filesystem abstraction, temporary-directory backend, snapshots/rollback, tool validation, risk-based permissions, and the five initial filesystem tools.

The temporary-directory backend is a development and test backend. It is not the final Android workspace implementation. Android SAF support is still deferred; the permission-review UI was added in later phases.

> **Later evolution (2026-12-17):** Phase B remains the filesystem tool layer. The
> temporary-directory backend is still the only backend. The agent now integrates these
> tools; C2/C3/C4.1 added permission review and the Permission Prompt Mode, and M1
> generalized the tool layer (capabilities/availability, optional `ToolContext`
> dependencies, structured failure outcomes, and the app-scoped registry factory). The
> non-goals below describe Phase B's original scope.

---

## 1. Structure

```
lib/core/filesystem/
  file_system_entry.dart          Entry metadata
  workspace_path.dart             Relative-path normalization + traversal guard
  sandbox_file_system.dart        Backend-independent contract + exceptions
  temp_directory_file_system.dart Development/test backend
  snapshot_storage.dart           Snapshot byte storage contract + directory store
  file_snapshot_service.dart      Capture, checksum, restore

lib/core/ai/agent/tools/
  agent_tool.dart                 Tool contract, ToolContext, ToolResult,
                                  ToolCapability/ToolAvailability/ToolEnvironment
  tool_arguments.dart             JSON-schema-subset validator + typed accessors
  tool_exceptions.dart            Tool failure exception hierarchy
  tool_registry.dart              Registration, lookup, environment filtering
  tool_registry_factory.dart      App-scoped tool composition point
  tool_permissions.dart           Risk-based approval policy
  tool_executor.dart              Validate -> authorize -> execute
  tool_outcome.dart               Structured tool failure outcomes
  filesystem_tool_support.dart    Error mapping + snapshot helpers
  filesystem_tools.dart           Registry with the five filesystem tools
  filesystem/read_file_tool.dart
  filesystem/create_file_tool.dart
  filesystem/edit_file_tool.dart
  filesystem/organize_files_tool.dart
  filesystem/search_files_tool.dart
```

## 2. Filesystem Contract

`SandboxFileSystem` exposes stat/exists/list/read/write/create-directory/move/copy/delete over workspace-relative paths. It does not expose the workspace's absolute path, so a SAF backend can implement it without leaking Android document URIs into tools.

`ToolContext` carries per-call dependencies: an optional `SandboxFileSystem`, an optional `FileSnapshotService`, and optional task, workspace, and tool-call identifiers. Tools never construct storage themselves. They call `requireFileSystem()`, `requireTaskId()`, or `requireSnapshots()`, which throw a clear `ToolExecutionException` when a dependency is missing. General-domain tools can run without any workspace filesystem.

### Path safety

`WorkspacePath.normalize` rejects:

- absolute paths (POSIX or drive-letter form),
- parent traversal after normalization (`..`, `a/../../b`),
- backslashes (portability),
- null bytes.

The temporary backend resolves every path in two stages: the parent chain is always verified to resolve inside the canonical workspace root, and — for reads — a symbolic link at the final component must also resolve inside the root (a broken link or one that escapes the root throws a clear error). Mutation methods (`writeBytes`, `writeText`, `createDirectory`, `copy`) refuse to run when the final component is a symbolic link, so a write can never land on a link's target.

Symbolic links themselves are safe to manage at the backend level:

- In `TempDirectoryFileSystem`, `exists`, `stat`, `delete`, `readSymlink`, and `move` treat the final component as the entry itself, so broken links and links that point outside the workspace can be inspected, moved, and deleted at the backend layer without touching their targets. Deleting a link removes only the link, never its target.
- User-facing tools are intentionally stricter: `organize_files` rejects symbolic links as both source and destination for `move`, `rename`, and `copy` (only `delete` operates on a link itself). Backend support for moving links does not imply tool-layer support.
- `readSymlink` returns the raw stored target without following it or validating where it points.
- `stat` and `list` report a link's target size and modification time only when the target stays inside the workspace; broken or outside links fall back to size 0 and the current time.
- `list` never follows links; it returns them only when `includeSymlinks` is true.

Residual limitation: validation and use are separate filesystem calls, so a hostile concurrent process could swap a path between them (TOCTOU). This is acceptable for app-private storage and tests; the future SAF backend must rely on Android document permissions instead.

## 3. Tools

| Tool | Risk | Purpose |
| :--- | :--- | :--- |
| `read_file` | safe | Read UTF-8 text (default 100 KB, max 5 MB). |
| `search_files` | safe | Search names and/or content; file-level results with line numbers and short previews. |
| `create_file` | destructive | Create text; overwrite requires `overwrite: true` and snapshots the original. |
| `edit_file` | destructive | Literal text replacement; rejects ambiguous matches unless `replace_all` is set. |
| `organize_files` | destructive | `move`, `copy`, `rename`, `create_directory`, `delete`; snapshots affected files. (`move`, `rename`, and `copy` reject symbolic links as source or destination; `delete` can remove a link itself.) |

Terminal commands are intentionally not implemented.

## 4. Validation and Permissions

`ToolArgumentValidator` supports the schema subset used by tools: object/properties/required/additionalProperties, string length, numeric range, boolean, array/items/count bounds, and enum values.

`organize_files.parameterSchema` carries a non-standard `requiredByOperation` key that `ToolArgumentValidator` consumes. The original tool schema is not changed: `AgentPromptBuilder._sanitizeSchema()` makes a copy of each schema and removes `requiredByOperation` from that copy before tool specifications are written into the execution prompt. A provider that enforces strict JSON Schema therefore never sees the non-standard key, while the validator still reads it from the original schema.

Tool availability is checked first: `ToolRegistry.availableIn(environment)` removes tools
whose `availability` requirements are not satisfied, and `AgentTool.availability` defaults
to no requirements.

`ToolExecutor` always validates arguments before authorization and execution.
`ToolPermissionPolicy` is risk-based and configured per permission mode:

- in Ask-every-time, nothing is auto-approved and no task-level approval is cached;
- in Ask-for-risky (default), safe tools are auto-approved, destructive tools require
  approval and may use `Allow for task`, and sensitive/external tools require per-call
  approval;
- in Auto (`never_ask`), all four risk levels are auto-approved and no prompts are shown;
- an explicit `denied` decision is final in every mode, configured hard blocks still
  apply, and unknown risk values are rejected.

The executor preserves `ToolException` subclasses and wraps unexpected errors in
`ToolExecutionException`. Ordinary execution failures are converted to a
`ToolExecutionOutcome`: a stable `ToolErrorCode` (`unknown_tool`, `invalid_arguments`,
`permission_denied`, `execution_failed`), a safe model message, a user message, and an
internal diagnostic. Permission-request failures, cancellation, and inference failures
use separate control paths and are not represented as structured tool outcomes.

## 5. Snapshots and Rollback

`FileSnapshotService` writes original bytes to a `SnapshotStorage` outside the workspace and records a row in `file_snapshots` with an FNV-1a 64-bit checksum formatted as 16 unsigned lowercase hex digits.

- `capture` rejects unknown `kind` values, checks that a `symlink` capture really targets a link and a `directory` capture really targets a directory, and rejects missing files and files above the snapshot limit (5 MB).
- `rollback` loads the snapshot and verifies the checksum before touching the workspace, clears conflicting entries, recreates missing parent directories, and sets `restored_at`. Unknown kinds fail before any mutation.
  - A file snapshot removes a conflicting symlink (without following it) and refuses to replace a directory.
  - A directory snapshot removes a conflicting symlink and is a no-op when a directory already exists, but refuses to replace a file.
  - A symlink snapshot removes whatever occupies the path first — including a non-empty directory — **without following any links inside it**, recreates missing parents, and writes the raw stored target. Removing the directory mirrors the destructive change the snapshot was taken for, and it never touches an outside target reachable through a link inside that directory.
- `rollbackTask` restores all unrestored snapshots for a task newest-first, so the oldest original content wins when a file was edited repeatedly. Snapshots are ordered by `createdAt` and then by a dedicated `creation_order` integer column assigned by a SQLite `AFTER INSERT` trigger, so captures with identical timestamps still restore deterministically in true creation order regardless of UUIDs or `VACUUM`. Nested symbolic links restore correctly because their parent directories are recreated first (child snapshots are newer than their directory snapshot).
- Snapshot storage is cleaned up if the database insert fails. `DirectorySnapshotStorage` verifies that each locator resolves inside the snapshot directory before reading or deleting, and refuses to save through a planted symbolic link.

Tools snapshot before overwriting, editing, moving, renaming, or deleting. Destructive tools refuse symbolic-link paths before capturing, so a rejected mutation never leaves a snapshot behind; `delete` still removes links themselves because cleanup and rollback depend on it.

**Rollback limitation:** rollback restores the prior content captured in snapshots; it does **not** remove files or directories that were newly created during the task. Creating a new entry is not a destructive edit, so it is not snapshotted and no snapshot records that the path did not previously exist. For example, moving a file to a new destination restores the source but leaves the moved copy at the destination.

## 6. Explicit Non-Goals

Not implemented in Phase B:

- Android SAF backend or native channel.
- Permission-review UI, durable approval records, or per-task permission caching.
- Agent loop, prompts, model integration, or tool-call recording.
- Terminal/shell execution.
- Workspace selection UI.
- Snapshot pruning/retention policy.

## 7. Integration Contract for Later Phases

1. Implement `SandboxFileSystem` for a selected SAF tree; reuse `WorkspacePath` rules.
2. Add production `SnapshotStorage` under app support storage.
3. Construct `ToolContext` with the active task/workspace ids.
4. Build the app-level registry with `createAgentToolRegistry()` (passing constructor-injected domain tools as needed) and execute through `ToolExecutor`. The runner filters that registry per task with `ToolRegistry.availableIn(environment)`; it does not mutate the base registry.
5. Record tool calls and approval decisions in `agent_tool_calls` from the agent loop.

No tool or agent-engine rewrite is required to switch backends.

## 8. Journaled Filesystem Actions and Reversal (M7-T1 T9)

Every mutating filesystem tool now requires `ToolContext.filesystemActions`. When it is missing the tool throws before any filesystem access; there is no snapshot-only fallback. `AgentWorkspace` always composes a `FilesystemActionJournal`, so production tasks cannot mutate a workspace without journaling.

- **Intent before mutation.** One `domain_action_journal` entry is inserted per mutating tool call with `domain = filesystem`, the action (`write`, `edit`, `move`, `copy`, `mkdir`, `delete`), the primary target path, and two JSON manifests. Each manifest lists workspace-relative paths with their kind (`missing`, `file`, `directory`, `symlink`), an FNV-1a checksum for files and raw symlink targets, and a snapshot id for every existing prior path. The expected manifest is computed **before** the mutation, so a crash can never leave a mutation without a recorded expectation.
- **Snapshots hold prior bytes.** The journal captures them through `FileSnapshotService`; a 5 MB per-file cap applies. FNV-1a detects accidental changes only and is never cryptographic protection.
- **Reversal.** `FilesystemReversalHandler` validates the manifests and every snapshot's ownership (task id, workspace, path, kind, checksum) before touching anything. Each path is classified as prior, expected, or other. Deleted paths are restored parents-first; overwritten content is restored only while the path still matches the expected state; created paths are removed last, children-first, and created directories only when empty. Every step is verified, and paths that escape the workspace are rejected.
- **Outcomes.** All paths verified in prior state → `reversed` with no report (this includes a no-op after a crash before mutation). A path changed by the user → `skipped` with a durable report, user data kept. Damaged snapshot or I/O failure → `failed` with a report and the entry preserved for T13 recovery. Failed and reversing entries are never retried automatically, and `rollbackTask()` is not used for cancellation reversal.
- **Closeout.** `TaskCloseout` acts only on tasks persisted as `completed`. It discards the journal entries of every domain (filesystem and Notes) and the task's filesystem snapshots. It preserves everything when a failed or reversing entry of any domain exists, deletes snapshot storage before rows with ownership re-checked, and keeps entries if cleanup fails. Cancelled or failed tasks are never closed out.
- **Limits.** Files above 5 MB are kept and reported; directory contents are not checksummed (only existence); a third state from a partially completed write is kept, not guessed; permissions and timestamps are not restored; hard links and special files are unsupported; a TOCTOU window between verification and mutation remains.

### Read-only recovery assessment (M7-T1 T13)

`JournalRecoveryService` summarizes unresolved recovery state without changing it. It reads journal entries, task status, snapshot rows, and the existing allowlisted reversal reports, and returns `TaskRecoveryAssessment` values (counts per journal status, safe messages, and snapshot availability). Snapshot checks are delegated to `SnapshotPresenceProbe`: `FileSnapshotPresenceProbe` only checks locators inside the approved snapshot storage root, rejects traversal and symbolic-link escapes, and reports `present`, `missing`, or `unknown`. A missing or unknown backup is never proof that an action was reversed or that data may be discarded.

Snapshot path containment and symbolic-link resolution are checked before file existence. These checks reduce risk but cannot eliminate every race: Dart's path-based filesystem API provides no atomic guarantee, so a path may change between the check and the existence test. `unknown` is returned whenever safety cannot be confirmed, and no claim is made that every possible symbolic-link race is prevented.

Workspace provisioning has the same limitation. Pre-creation and post-creation checks reject existing links and redirected parents, but a directory could still be redirected between filesystem operations. Empty directories outside the approved location may remain; no workspace database row or snapshot data is created there when validation fails.

The assessment appears on the History task-detail page only when recovery data exists. It is informational: no automatic recovery runs at startup or elsewhere, no retry or dismissal is offered, and unresolved journal entries, failure reports, and snapshots are preserved.

### Explicit recovery of preserved entries (M7-T1 T15)

`JournalReversalService.recoverTaskActions` is the explicit, user-initiated retry path for entries a previous attempt left `failed` (a reversal did not complete safely) or `reversing` (an attempt was interrupted). It is never automatic and never touches `pending` entries, which belong to cancelled-task cleanup. `DomainActionJournalDao.claimForRecovery` only claims an entry while its exact id, owning task, status, and attempt count still match what was read, so a stale screen or a competing caller cannot run the same attempt twice. After the claim, the same handlers and finalization rules as ordinary reversal apply: handlers re-check the live domain state against the recorded expected state, verified reversals are resolved and deleted, kept actions get a durable report, and failed attempts stay preserved with a new report. The History recovery card offers the action only while preserved entries remain, asks for confirmation, and reports only the verified summary counters.
