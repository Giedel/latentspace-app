# LatentSpace — AI Development Instructions

Permanent rules for every contributor and AI coding agent in this repository. Do not add
task progress, branch names, commit hashes or PR numbers here.

LatentSpace is a Flutter/Dart, local-first personal AI assistant for notes, scheduling,
finance, memory, internet research and everyday tasks. A model running on the device
answers requests and acts through tools.

## Sources of truth

1. Source code and tests.
2. `docs/architecture/`.
3. `docs/roadmap/PROJECT_MILESTONES.md`, for milestone scope and acceptance criteria.
4. `README.md` for the product, `CHANGELOG.md` for history.

Check the current state instead of trusting an old report, plan or chat. A planned feature
is not an implemented one. If sources conflict and the answer changes the work, ask.

## Commands

| Purpose | Command |
|---|---|
| Get dependencies | `flutter pub get` |
| Analyze | `flutter analyze` |
| Focused tests | `flutter test --reporter=compact <path>` |
| Every test | `flutter test --reporter=compact` |
| Debug APK | `flutter build apk --debug` |
| Whitespace and patch errors | `git diff --check` |

## Working on a task

1. Check the branch and working tree. Changes you did not make belong to someone else:
   leave them alone.
2. Read the code involved, its callers and its tests. Check that the behavior does not
   already exist.
3. Make the smallest change that fully solves the problem. Fix a related defect only if the
   task needs it, and say so. Leave other cleanup and future ideas out.
4. Ask one focused question if a missing decision blocks safe work. Present major
   architectural changes for approval before building them.
5. Verify, then read the whole diff as a reviewer would.

For roadmap work, use the task IDs and acceptance criteria that exist. Do not invent, rename,
reorder or skip tasks, and mark one complete only when its criteria are verified.

## Architecture

- Keep UI, application coordination, domain logic and data access separate. Follow the
  existing feature-based structure and reuse what is there.
- Domain services own validation, business rules and database transactions. UI and agent
  tools call these services and never reach the database directly.
- Pass clear models and typed results between layers.
- Avoid circular dependencies, hidden global state, and abstractions without a present use.

### AI and agent execution

- Reuse the existing runtime, coordinator, runner, tool executor and permission policy. Do
  not add a second agent loop or executor.
- The application owns tool availability, permissions, validation, approval and audit. A
  model's statement never grants permission.
- Preserve risk classifications, permission modes, denial, cancellation and audit.
- Treat conversation context, memories and tool results as data, not as authorization or
  verified facts. Keep context bounded.
- Tell the user something succeeded only when its result says so. If the intent or target is
  unclear, ask instead of guessing.
- Do not expose the filesystem or other powerful tools just to make routing easier.

## Code

- Follow the formatter, lints and existing naming. Prefer clear control flow to clever code.
- Give each file one responsibility. More than 300 lines is a warning sign, not a reason to
  split code into fragments.
- Comment on why something is needed, not on what the code already says.
- Never ignore an error silently. Give the user a useful message and keep the diagnostics.
- Handle the failures that apply: offline, timeout, invalid or partial data, denial,
  cancellation, app restart and migration failure.
- Retries are bounded. Never repeat a consequential action unless repeating it is safe.
- Keep long work off the UI thread and release resources. Optimize for a measured need.

### Dependencies

Add one only when existing packages and platform APIs cannot do the job. Use the latest
compatible stable release, check its maintenance and license, and explain why it is needed.
Do not update all dependencies at once.

## Tests

- Add tests for new behavior and bug fixes, including denial, cancellation, invalid input and
  failure where relevant. Write the failing test first when practical.
- Keep tests deterministic and off the network.
- Run focused tests while working. Before a merge, run `flutter analyze` and every test, plus
  a build if the change affects packaging, startup or platform code.
- Never delete, skip or weaken a test to get a pass.
- Report only checks you ran and saw finish. Passing analysis, tests or a build does not prove
  that a feature works on a device.

## Security and user data

- Keep personal data on the device. Send it to an external service only when the feature and
  the user's permission allow it.
- Never put secrets or personal data in commits, logs, tests or reports. Notes, schedules,
  finance data and memories are personal data.
- Validate untrusted input at the boundary, and give tools the least access they need.
- Do not add analytics, telemetry or remote data collection without approval.
- Protect user data in updates, deletion, migration and recovery.
- Report security concerns. Do not work around them quietly.

## Git and pull requests

- Use one focused branch per task. Stage only files that belong to it.
- Never force-push, rewrite shared history, amend published commits, or commit build output.
- Never discard work, stashes, patches, worktrees or recovery files you did not create.
- Title: `<type>(<area>): <summary>`, with type `feat`, `fix`, `docs`, `refactor`, `test` or
  `chore`. Example: `fix(chat): block ambiguous intent execution`.
- Body: what changed and why, exact test results, limitations, and a
  `Proposed Changelog Entry`.
- Merge only with the project owner's approval, after checks pass and review comments are
  resolved. Then verify the updated target branch.
- Agree on changes to shared interfaces or data models before dependent work starts. Resolve
  conflicts by reviewing both sides.

## Changelog and versions

- Do not edit `CHANGELOG.md` in a pull request. The project owner adds the approved entry at
  the top, in the existing format, and assigns its version.
- The changelog is append-only. Propose a correction instead of changing an old entry.
- Development entries use `MAJOR.MINOR.PATCH-dev.NUMBER`; numbers are never reused. They do
  not change `pubspec.yaml`.
- Releases follow Semantic Versioning. Change the app version only for a release.

## Documentation

Update architecture documents when behavior or design changes, and `README.md` when setup,
features or usage change. Describe what the code does, not what is planned.

## Reporting

Keep it short: what changed and why, the checks you ran with their results, PR or merge
status, and what is unverified or still at risk. Put failures first. If something is
unfinished, name it and call the task partially complete.
