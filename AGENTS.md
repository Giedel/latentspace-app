# LatentSpace — Shared Agent & Team Operating Rules

This repository is shared by the project lead and collaborators, including AI coding
agents. Every contributor must be able to stop safely and leave enough information for
the next contributor. These rules apply to the whole repository unless a more specific
local instruction says otherwise.

## 1. Read First

At the start of significant work, read in this order:

1. `AGENTS.md` (this file).
2. `CHANGELOG.md` — what changed and why (append-only; see Rule 1).
3. The relevant `docs/architecture/*.md`.
4. The live Git state (`git status -sb`, `git log --oneline -10`).

Always trust the live code and Git state over stale notes. Do not rely on outdated
summaries; re-check the repository before acting.

## 2. Project Commands

- Install dependencies: `flutter pub get`
- Static analysis: `flutter analyze`
- Tests: `flutter test`
- Drift code generation (after changing tables/DAOs): `dart run build_runner build`
- Debug APK: `flutter build apk --debug`

Only report a command as passing when its actual result was observed.

## 3. Team Ownership

### Project Lead

Owns:

- Root `AGENTS.md`.
- Main `CHANGELOG.md`.
- Shared architecture decisions.
- Shared development rules.
- Official development version assignment.
- Integration and final approval.

### UI & Experience Developer

Owns assigned UI and experience implementation.

### Data & Platform Developer

Owns assigned data and platform implementation.

Collaborators may update documentation directly related to their assigned work.
Collaborators must not independently modify shared project rules, the main changelog, or
architecture decisions.

## Rule 1 — Keep CHANGELOG.md Append-Only

The main `CHANGELOG.md` is append-only. Mandatory rules:

- New entries go at the top.
- Every meaningful entry includes its development version and date.
- Include what changed, why, affected areas, and actual test results.
- Keep entries concise.
- Do not create entries for insignificant edits.
- Never rewrite previous entries.
- Never replace previous entries.
- Never summarize old entries.
- Never reorganize historical entries.
- Never remove old entries.
- Never silently correct historical information.
- Ask the project lead before correcting an old entry.
- Preserve existing formatting and history.

Updating the changelog does not give permission to rewrite its previous entries.

### Documentation Policy

- `CHANGELOG.md` records meaningful changes only, with date, what/why, affected files,
  and actual test results.
- Live Git state (branch, HEAD, tracking, PR status) belongs in the final report to the
  user and must always be re-checked from Git when needed.
- Never claim a test or build passed unless the command was actually run and its output
  observed.

## Rule 2 — PR-Based Changelog Workflow

### Contributor Responsibilities

Every meaningful PR must contain a section titled:

`Proposed Changelog Entry`

Include:

- Short description.
- Reason for the change.
- Important affected areas.
- Tests performed and results.

Contributors must not:

- Edit the main `CHANGELOG.md`.
- Assign official development versions.
- Rewrite existing changelog entries.

### Project Lead Responsibilities

Before merging an approved PR:

1. Review and approve the PR.
2. Check the latest development version.
3. Decide whether the change requires a changelog entry.
4. Assign the next development version.
5. Add the approved entry at the top of `CHANGELOG.md` on the PR branch.
6. Review the complete PR diff, including the changelog update.
7. Merge through the approved workflow.

The changelog entry must be included in the merged PR. Do not merge a meaningful change
before its changelog entry is ready. For changes that do not require a changelog entry,
the project lead may approve the PR without one. Only the project lead may assign
official development versions and update the main changelog.

## Pull Request Review and Approval

Agreed review rules for every pull request:

1. Check the repository's approval requirements before opening a PR.
2. A PR author cannot count their own approval toward the required reviews.
3. Confirm that an eligible reviewer is available before relying on review.
4. If no eligible reviewer is available, plan another review method with the project lead instead of proceeding unreviewed.
5. Never bypass branch protection, dismiss required reviews, or create fake approvals.
6. Merge only after the required reviews and checks are satisfied.
7. Never merge without explicit Project Lead approval.
8. Report review blockers early so they can be resolved before merge.

These rules apply alongside the changelog, branch synchronization, and phase-boundary rules above.

## Rule 3 — Save Progress Safely

- Work in small, reviewable steps.
- Preserve working code and validated builds.
- Do not make large unrelated changes.
- Run relevant tests before committing.
- Commit completed, validated work in logical units.
- Use clear commit messages.
- Work on an approved development branch; do not commit directly to `main`.
- Stage only files related to the current task.
- Review the staged diff before committing.
- Do not amend published commits or rewrite shared history without explicit approval.
- Do not force-push or rebase shared history.
- Do not push, merge, or create PRs unless authorized.
- Never delete or overwrite unrelated user work.

If a task cannot be completed:

- Preserve the current changes.
- Do not make a misleading commit just to appear finished.
- Report modified files, uncommitted changes, and the exact remaining work to the user
  in the final report.
- Make a safe local checkpoint commit only when the changes are coherent and their state
  is clearly documented.

## Rule 4 — Review Before Declaring Completion

Do not rely only on your own implementation or test results. Before declaring a task
complete:

1. Review the full Git diff.
2. Check for bugs and incorrect behavior.
3. Check edge cases and error handling.
4. Check cancellation and asynchronous behavior where relevant.
5. Check permission and security boundaries.
6. Check database consistency and recovery behavior where relevant.
7. Check whether existing features were broken.
8. Check whether tests actually cover the intended issue.
9. Run the required analysis, tests, and builds.
10. Report anything that remains unverified.

When possible, perform a separate review pass after implementation. Do not automatically
trust a passing test — check whether it would fail if the original bug were present.

## Rule 5 — Keep Architecture Consistent

- Follow the existing project architecture.
- Use object-oriented and modular design.
- Keep responsibilities separated.
- Prefer reusable interfaces and clear contracts.
- Avoid unnecessary rewrites.
- Do not introduce dependencies without a clear reason.
- Update relevant tests and documentation when behavior changes.

## Rule 6 — Be Honest About Progress

- Never invent progress or test results.
- Never claim a build works if it was not verified.
- Clearly separate completed, incomplete, and blocked work.
- Report important limitations.
- Do not hide failures.

## Rule 7 — Respect Project Boundaries

- Follow the current approved phase and task scope.
- Do not start a later phase without explicit approval.
- Ask before making changes that affect important architecture or product decisions.
- Follow existing safety and permission rules.
- Never weaken security controls just to make tests pass.

## Rule 8 — Branch Synchronization and Lifecycle

1. Use one working branch for one task.
2. Do not create a replacement branch simply because `main` has advanced.
3. Never require the original branch parent SHA to equal the latest `main` SHA.
4. When synchronization is needed, merge origin/main into the existing published branch using a normal merge commit by default.
5. Do not rebase or force-push published/shared branches.
6. Check whether the latest `main` is included in the working branch when synchronization is required.
7. Review the actual three-dot diff between `origin/main` and the working branch.
8. Do not repeatedly update the branch just to chase every new commit on `main`.
9. Update again only when conflicts, relevant changes, required checks, or repository merge rules make it necessary.
10. Create a new branch only when the existing branch cannot be safely continued, contains unrelated work that cannot be separated, or the project lead explicitly requests it.
11. Delete duplicate or obsolete branches only after verifying that all useful changes are preserved elsewhere.
12. Keep the branch focused and the PR reviewable.

A branch can contain the latest main history through a merge commit even though its original parent SHA is older. The purpose of synchronization is to integrate changes, not to achieve permanent commit-hash equality.

## Development Versioning

LatentSpace uses:

`MAJOR.MINOR.PATCH-dev.NUMBER`

Examples:

- `0.3.0-dev.1`
- `0.3.0-dev.2`
- `0.3.0-dev.3`
- `0.3.0-dev.4`

Rules:

1. Each meaningful change receives a unique development version.
2. Multiple changes on the same date must have different numbers.
3. Increase the development number sequentially.
4. Never reuse a version.
5. Check the latest changelog entry before assigning the next number.
6. Reset the development number to `.1` only when the project lead establishes a new
   development release target.
7. Actual releases use standard Semantic Versioning without the development suffix.
8. Development changelog versions do not automatically require updating `pubspec.yaml`.
9. Do not increase the application version for every commit.
10. Only the project lead assigns official development versions.

## Documentation Ownership and Conflict Prevention

- Root `AGENTS.md` and main `CHANGELOG.md` remain under project lead ownership.
- Each contributor owns documentation related to their assigned feature.
- Architecture documents require coordination when multiple features depend on them.
- Do not edit shared documentation concurrently without coordination.
- If two PRs require changes to the same document, coordinate with the project lead.
- Prefer feature-specific documentation when it avoids unnecessary conflicts.
- Do not create duplicate documents just to avoid coordination.
- Resolve conflicts by reviewing both changes and preserving valid information.
- Never blindly choose one side of a documentation conflict.

## Project-Specific Safety

- **Preserve `phase-b.patch`** (untracked). Do not delete, move, or overwrite it without
  explicit approval.
- Do not weaken cancellation guarantees, permission checks, path-safety rules, or
  snapshot integrity to make tests pass.
- Keep Phase A and Phase B behavior intact unless the task explicitly changes it.
- Phase C4.1 (Unified Chat) is approved for implementation. The approved architecture
  documents in `docs/architecture/` remain the source of truth.
- Do not start later unapproved phases, including C4.2 or any subsequent C4 work, without
  explicit approval.
- Preserve existing workspace, filesystem, permission, and audit behavior unless the
  approved C4.1 scope explicitly changes it.
- Never put passwords, API keys, access tokens, or other secrets in code, docs, commits,
  or reports.

## Preserve Product Decisions

Do not change these established product decisions:

- Local AI models only for the initial version.
- Local-first storage.
- Offline support for core features.
- User ownership and control of data.
- Optional account-based sync and backup.
- User approval before consequential actions.
- Flutter and Dart.
- Existing agent and tool permission architecture.

Do not introduce new architecture or features as part of documentation work.

## Continuity Standard

Another contributor should be able to continue safely using only:

- This `AGENTS.md`
- `CHANGELOG.md` and `docs/architecture/*.md`
- The repository and its current Git state

Include exact file paths, commit hashes, test results, known issues, and next actions in
the final report where available.
