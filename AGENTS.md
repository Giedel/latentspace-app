# LatentSpace — Agent Operating Rules

This repository is worked on by AI coding agents across sessions. Every agent must be able to stop at any point and leave enough information for the next agent to continue safely. These rules apply to the whole repository unless a more specific local instruction says otherwise.

## 1. Read First

At the start of significant work, read in this order:

1. `AGENTS.md` (this file).
2. `HANDOFF.md` — current phase, Git state, unfinished work, and next steps.
3. `CHANGELOG.md` — what changed and why.
4. The relevant `docs/architecture/*.md`.
5. The live Git state (`git status -sb`, `git log --oneline -10`).

Never rely on an old handoff report alone. If `HANDOFF.md` disagrees with Git or the code, trust the code and Git, and update the handoff.

## 2. Project Commands

- Install dependencies: `flutter pub get`
- Static analysis: `flutter analyze`
- Tests: `flutter test`
- Drift code generation (after changing tables/DAOs): `dart run build_runner build`
- Debug APK: `flutter build apk --debug`

Only report a command as passing when its actual result was observed.

## Rule 1 — Maintain HANDOFF.md

- Read `HANDOFF.md` before starting significant work.
- Update it when important progress is made.
- Update it before stopping, handing over, or reaching a context/usage/time limit.
- Record unfinished work and exact next steps.
- Record the latest verified Git status and commit.
- Do not leave another agent guessing.

Update it at these triggers:

1. When starting a significant task (record goal and scope).
2. After completing an important milestone.
3. After an important architecture or implementation decision.
4. After a successful or failed validation run.
5. After creating a commit.
6. Before handing work to another agent.
7. Before stopping due to a context/token/usage/time limit.
8. When a blocker prevents further progress.

The handoff must describe the actual current state, not the intended state.

### Documentation Policy

- `HANDOFF.md` records stable project knowledge, current phase scope, and next steps. Do **not** write transient branch names, per-branch HEAD SHAs, or PR numbers into it.
- Live Git state (branch, HEAD, tracking, PR status) belongs in the final report to the user and must always be re-checked from Git when needed.
- `CHANGELOG.md` records meaningful changes only, with date, what/why, affected files, and actual test results.
- Never claim a test or build passed unless the command was actually run and its output observed.

## Rule 2 — Save Progress Safely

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
- Record modified files, uncommitted changes, and the exact remaining work in `HANDOFF.md`.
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
- The current implementation scope is Phase C3 (user approval interface). Do not start Phase C4 or other later phases without explicit approval.
- Never put passwords, API keys, access tokens, or other secrets in code, docs, commits, or handoff notes.

## Handoff Quality Standard

Another agent should be able to continue using only:

- `HANDOFF.md`
- This `AGENTS.md`
- The repository and its current Git state

Include exact file paths, commit hashes, test results, known issues, and next actions where available.
