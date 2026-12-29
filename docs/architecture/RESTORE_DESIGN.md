# Restoring a backup

**Status:** Approved by the project owner on 2026-12-29 and built in
`lib/core/backup/database_restore.dart` (B-06) and `lib/features/backup/` (B-07).
**Date:** 2026-12-29

## Decision

A restore is **prepared while the app runs and applied at the next start**, before the
database opens.

Closing the database in a running app is the alternative. `main` opens it once and hands it
to the notification service, and providers, agent runs and streams hold it too. Missing one
of them would write to a file that is being replaced. At a start nothing holds it yet.

## Steps

**Prepare**, in the running app. Nothing the user has is changed, so any failure just stops.

1. Refuse while an agent task or a model reply is running.
2. Copy the backup to `restore/candidate.sqlite` beside the database and check its integrity.
3. Read its schema version. Refuse a newer one, or a file that is not a LatentSpace database.
4. Open the copy with `AppDatabase`, which migrates an older schema. A migration that fails
   does so here and not on the user's data. Close it and check its integrity again.
5. In the copy, restart the 30 days of the Trash and set the assistant back to asking first.
   Otherwise a start could erase items the user restored the backup for, or bring back an
   "Auto" permission the user has since turned off.
6. Rename it to `restore/ready.sqlite`. This one step makes the restore pending.
7. Show a screen that cannot be dismissed, with "Close LatentSpace" and "Cancel restore".

**Apply**, inside `AppDatabase.open`, before the file is opened.

1. No `ready.sqlite`: open as usual. Leftover candidates are deleted.
2. Check the integrity of `ready.sqlite`.
3. Open the current database directly, finish its write-ahead log and close it. Create the
   **safety backup** in the backup folder from it, unless this restore already made one.
4. Delete the `-wal` and `-shm` files. An old log must never meet the new file.
5. Rename `ready.sqlite` over `latentspace.sqlite`. This is the only moment data changes.
6. Open as usual. Existing startup work then marks interrupted tasks and rebuilds the
   scheduled reminders, which also cancels alerts for reminders that are gone.

## When something goes wrong

| Event | Result |
|---|---|
| Damaged file, newer schema, failed migration | Refused while preparing; data unchanged |
| Crash while preparing | Still pending nothing; the candidate is deleted at the next start |
| Crash while applying, before the rename | Current data is in place; the next start applies again |
| Crash after the rename | The restore is complete |
| Safety backup fails, for example a full disk | The restore is dropped, current data opens, and the user is told |
| Restored data is not what the user wanted | The safety backup is in "Your data" and can be restored |

The result is written to a small file, so the first screen after the start can say whether
the restore worked.

## A backup from outside the app

"Add a backup from a file" copies a file the user picks into the backup folder
(`BackupLibrary.addFile`). It is then an ordinary backup, restored by the steps above.

- The copy stops at once when the file is not a SQLite database.
- It gets the checks of a restore (`checkBackup`). A refused or interrupted copy is deleted.
- Triggers and views that the app did not create are refused, by their full text. A trigger
  could turn the assistant's permissions back on after the restore reset them. When a trigger
  of the app changes, its old text stays in `AppDatabase.triggers` for older backups.
- The date comes from the file name, else from the last change in the data, else from the
  import, because the user decides by that date.
- The same file is not added twice. A different file with the same time is kept beside it.

## Not covered by a backup

Workspace files, file snapshots and the model are outside the database. After a restore, an
undo that needs a missing snapshot reports that it cannot run. The user is told before
confirming that a restore replaces everything since the backup, apart from these files.

## Tests

`test/core/backup/database_restore_test.dart` covers: success; damaged file; older and newer
schema; failed migration; full disk during the safety backup; a stop after each apply step
followed by a second start; a leftover `-wal` file. `backup_import_test.dart` covers files from
outside the app.
