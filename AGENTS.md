# LatentSpace — Agent Operating Rules

This repository is worked on by AI coding agents across sessions. Every agent must be able to stop at any point and leave enough information for the next agent to continue safely. These rules apply to the whole repository unless a more specific local instruction says otherwise.

## 1. Read First

At the start of significant work, read in this order:

1. `AGENTS.md` (this file).
2. `CHANGELOG.md` — what changed and why.
3. The relevant `docs/architecture/*.md`.
4. The live Git state (`git status -sb`, `git log --oneline -10`).

Never rely on an old handoff report alone. The project no longer uses a handoff file; trust the code, Git state, and `CHANGELOG.md`.

## 2. Project Commands

- Install dependencies: `flutter pub get`
- Static analysis: `flutter analyze`
- Tests: `flutter test`
- Drift code generation (after changing tables/DAOs): `dart run build_runner build`
- Debug APK: `flutter build apk --debug`

Only report a command as passing when its actual result was observed.

- Work in small, reviewable steps.
- Preserve working code and validated builds.
- Do not make large unrelated changes.
- Run relevant tests before committing.
- Commit completed, validated work in logical units.
- Use clear commit messages.
- Do not amend published commits or rewrite shared history without explicit approval.
- Do not push, merge, or create PRs unless authorized.
- Never delete or overwrite unrelated user work.

If a task cannot be completed:

- Preserve the current changes.
- Do not make a misleading commit just to appear finished.
- Record modified files, uncommitted changes, and the exact remaining work in the Git state (checked live via `git status`).
- Make a safe local checkpoint commit only when the changes are coherent and their state is clearly documented.

## Rule 3 — Review Before Declaring Completion

Do not rely only on your own implementation or test results. Before declaring a task complete:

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

When possible, perform a separate review pass after implementation. Do not automatically trust a passing test — check whether it would fail if the original bug were present.

## Rule 4 — Keep Architecture Consistent

- Follow the existing project architecture.
- Use object-oriented and modular design.
- Keep responsibilities separated.
- Prefer reusable interfaces and clear contracts.
- Avoid unnecessary rewrites.
- Do not introduce dependencies without a clear reason.
- Update relevant tests and documentation when behavior changes.

## Rule 5 — Be Honest About Progress

- Never invent progress or test results.
- Never claim a build works if it was not verified.
- Clearly separate completed, incomplete, and blocked work.
- Report important limitations.
- Do not hide failures.

## Rule 6 — Respect Project Boundaries

- Follow the current approved phase and task scope.
- Do not start a later phase without explicit approval.
- Ask before making changes that affect important architecture or product decisions.
- Follow existing safety and permission rules.
- Never weaken security controls just to make tests pass.

## Project-Specific Safety

- **Preserve `phase-b.patch`** (untracked). Do not delete, move, or overwrite it without explicit approval.
- Do not weaken cancellation guarantees, permission checks, path-safety rules, or snapshot integrity to make tests pass.
- Keep Phase A and Phase B behavior intact unless the task explicitly changes it.
- The current phase is Phase C1 (PR #5). Do not start Phase C2/C3/C4 or other later phases without explicit approval.
- Never put passwords, API keys, access tokens, or other secrets in code, docs, commits, or handoff notes.

## Continuity Standard

Every agent should be able to continue using only:

- This `AGENTS.md`
- The repository and its current Git state
- `CHANGELOG.md` for meaningful development history

Include exact file paths, commit hashes, test results, known issues, and next actions where available. Verify the working tree state with `git status -sb` and `git log --oneline -5` before beginning work.

## Continuity Rules

Every agent must follow these continuity rules:

1. Read root `AGENTS.md` first.
2. Read `CHANGELOG.md` and relevant architecture documents.
3. Inspect the live Git state before working.
4. Put meaningful development history in `CHANGELOG.md` through the established changelog workflow.
5. Update architecture documents only when permanent architecture or decisions change.
6. Report current branch, commit, working tree, validation, and PR status in the final report.
7. Never create a handoff file or another document that duplicates this information.
