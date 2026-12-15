# Phase B — Filesystem Tool Layer

**Status:** Implemented (tool contracts and filesystem tools only)
**Date:** 2026-12-01
**Updated:** 2026-12-03 (symlink-hardening review fixes)
**Scope:** Sandboxed filesystem abstraction, temporary-directory backend, snapshots/rollback, tool validation, risk-based permissions, and the five initial filesystem tools.

The temporary-directory backend is a development and test backend. It is not the final Android workspace implementation. Android SAF support is still deferred; the permission-review UI was added in later phases.

> **Later evolution (2026-12-15):** Phase B remains the filesystem tool layer. The
> temporary-directory backend is still the only backend. The agent now integrates these
> tools, and C2/C3/C4.1 added permission review, task-scoped approvals, and the
> Permission Prompt Mode. The non-goals below describe Phase B's original scope.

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
  agent_tool.dart                 Tool contract, ToolContext, ToolResult
  tool_arguments.dart             JSON-schema-subset validator + typed accessors
  tool_registry.dart              Registration and lookup
  tool_permissions.dart           Risk-based policy
  tool_executor.dart              Validate -> authorize -> execute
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

`ToolContext` supplies the backend plus optional snapshot service and task identifiers. Tools never construct storage themselves.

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

`organize_files.parameterSchema` also carries a non-standard `requiredByOperation` key that only `ToolArgumentValidator` consumes. Before tool schemas are ever handed to an AI provider that enforces strict JSON Schema validation, that key must be stripped (or rewritten into standard constraints) so providers do not reject the schema. This is a prompt-integration requirement for a later phase; nothing sends schemas over the network today.

`ToolExecutor` always validates before authorization and execution. `ToolPermissionPolicy`:

- auto-approves safe tools,
- requires an `approved` decision for destructive, sensitive, or external tools,
- treats an explicit `denied` decision as final, even for safe tools,
- rejects unknown risk values.

The executor preserves `ToolException` subclasses and wraps unexpected errors in `ToolExecutionException`.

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
4. Build a registry with `createFilesystemToolRegistry()` and execute through `ToolExecutor`.
5. Record tool calls and approval decisions in `agent_tool_calls` from the agent loop.

No tool or agent-engine rewrite is required to switch backends.
