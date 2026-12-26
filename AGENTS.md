# LatentSpace — AI Development Instructions

These instructions apply to all contributors and AI coding agents working in this
repository. They define permanent project rules and development practices. They must not
contain temporary task progress, current branch names, commit hashes, PR numbers, or
milestone completion reports.

## 1. Project at a Glance

LatentSpace is a Flutter/Dart, local-first personal AI assistant. It is intended to help
people with everyday information and tasks, not just answer chat messages.

The product is designed to grow across capabilities such as:

- General AI assistance and task execution.
- Personal notes and knowledge.
- Scheduling, events, reminders, and to-dos.
- Internet research.
- Personal finance.
- Shared personal memory and knowledge.
Treat the repository, its current documentation, and its tests as the source of truth.
Do not assume that a planned capability is already implemented.

## 2. Start Here: Commands and Verification

Run commands from the repository root unless the project documentation says otherwise.

Common Flutter commands:

Purpose | Command

Get dependencies | `flutter pub get`

Static analysis | `flutter analyze`

Run all tests | `flutter test --reporter=compact`

Run one test file | `flutter test <path-to-test-file>`

Build a debug APK | `flutter build apk --debug`

Check whitespace and patch errors | `git diff --check`

Before using a command, check the installed Flutter/Dart versions and the repository's
configuration. If a command is unavailable or the environment lacks a required device,
emulator, SDK, or dependency, report that limitation instead of claiming verification.

Run the smallest relevant test set while developing. Before proposing a code PR, run
analysis and the full test suite when the environment permits. Run a build when the
change affects build, packaging, startup, platform integration, or release readiness.

Never say a check passed unless you ran it and observed a successful result. Clearly
separate checks that passed, failed, were skipped, or could not run.

## 3. Core Development Principles

Prioritize:

1. Readability.
2. Modularity.
3. Maintainability.
4. Efficiency.
5. Reliability.
6. Simplicity.
Write code that is easy to understand, read, and trace. Avoid unnecessary complexity and
overengineering. Do not sacrifice clarity for minor performance improvements.

- Keep projects clean and organized.
- Use meaningful folder and file names.
- Give each file one main responsibility.
- Separate UI, business logic, and data operations when appropriate.
- Group related functionality into modules.
- Avoid oversized files. Keep files below 300 lines when practical, but treat this as a
  guideline, not a reason to split code into meaningless fragments.
- Do not create unnecessary folders or empty placeholder files.
- Use clear and descriptive names.
- Keep methods and functions focused.
- Avoid deeply nested conditions and unnecessary abbreviations.
- Use consistent formatting.
- Add comments to explain important or complex logic, not to repeat the code.
- Avoid clever one-line tricks that reduce readability.

## 4. Source of Truth and Instruction Order

For project facts and implementation details, use this order:

1. The actual source code and tests.
2. Current architecture and design documentation.
3. `docs/roadmap/PROJECT_MILESTONES.md` for approved roadmap scope and task criteria.
4. `README.md` and `CHANGELOG.md` for project overview and recorded history.
5. This file for permanent development rules.
Read the relevant parts of these sources for the task. Do not repeatedly read large files
when a focused search or section is enough.

Follow system and platform safety requirements first. Within this repository, follow the
most specific applicable project instructions. More specific instructions may refine
general rules but must not violate higher-priority requirements. If instructions conflict
or the source of truth is unclear, explain the conflict and ask before making a major or
destructive decision.

## 5. Project Inspection Before Changes

At the start of each task:

1. Confirm the repository root, current branch, and working-tree status.
2. Inspect the latest relevant Git history and remote state when network access is
   available.
3. Read the applicable instructions and roadmap entry.
4. Identify the programming language, framework, and established architecture.
5. Locate the existing implementation, callers, related services, tests, and
   documentation.
6. Check whether the requested behavior already exists or is partly implemented.
7. Identify the smallest set of files likely to need changes.
8. Note unrelated local changes and preserve them.
Do not assume an earlier report, old chat, saved plan, or previous branch state describes
the current repository. Verify the live state before acting. Never assume that a project
is empty or that a feature does not exist. Never create duplicate files, classes, methods,
or functionality.

## 6. Product and Architecture Principles

### Product principles

- Keep LatentSpace local-first for personal data.
- Make user intent the center of the experience.
- Verify actions and results before telling the user they succeeded.
- Ask for clarification when intent, target, or required details are unclear.
- Do not take consequential actions without the required user approval.
- Make capabilities work together without creating separate, confusing assistant paths.

### Architecture principles

- Preserve the established architecture unless the task requires a justified change.
- Prefer feature-based, modular organization consistent with the existing codebase.
- Keep UI, application coordination, domain logic, and data access separate.
- Use object-oriented design, encapsulation, and composition where they improve clear
  ownership and testability.
- Prefer focused interfaces and abstractions when they provide real value.
- Avoid unnecessary inheritance, circular dependencies, hidden global state, and tightly
  coupled modules.
- Prefer established framework conventions.
- Reuse existing infrastructure instead of building duplicate frameworks.
- Do not force a folder structure that conflicts with the project's conventions.

### Folder responsibilities

Follow the existing repository structure. Where these names are used, their usual
responsibilities are:

- Pages: application screens.
- Components: reusable UI elements.
- Controllers: coordinate application behavior.
- Services: perform specific operations.
- Models: represent structured data.
- Repositories: manage data access.
- Sources: handle database, file, network, or other storage access.
- Core: shared infrastructure and application-wide utilities.
- Shared: reusable functionality used by multiple features.
Names and boundaries may differ when required by the established framework or architecture.
Do not move files merely to match this example.

### Domain and data ownership

- Domain services own domain operations and database transactions.
- Tools call the appropriate services; tools must not bypass service boundaries to
  manipulate the database directly.
- Keep data validation and business rules close to the domain that owns them.
- Keep storage details out of UI widgets and presentation code.
- Use clear models and typed results for data passed between layers.
- Handle migrations, transactions, and partial failures safely.
- Protect user data during updates, deletion, retries, and recovery.
- Choose storage methods appropriate to the project and avoid unnecessary duplication.

### AI and agent execution

- Reuse the existing AI runtime, coordinator, runner, tool executor, and permission
  policy where they already provide the required behavior.
- Do not add a second agent loop, duplicate tool executor, or competing orchestration
  layer without a strong, documented reason.
- The application owns tool availability, permissions, validation, approval, and audit.
- A model's interpretation or statement of approval never grants itself permission.
- Preserve risk classifications, permission modes, denial, cancellation, and audit paths.
- Treat external access and sensitive actions according to the existing risk and approval
  rules.
- Never expose filesystem or other powerful capabilities just to make routing easier.
- Keep context bounded and relevant. Treat retrieved conversation context as reference,
  not as authorization or verified facts.
- Handle tool failures and interrupted tasks without inventing successful outcomes.

## 7. Roadmap and Scope Control

`docs/roadmap/PROJECT_MILESTONES.md` is the source of truth for planned work.

- Read the relevant milestone and task before starting roadmap work.
- Use only task IDs and acceptance criteria that already exist in the roadmap.
- Do not invent, rename, reorder, or silently skip roadmap tasks.
- Do not mark a task complete until its acceptance criteria have been verified.
- If implementation reveals missing requirements or a roadmap conflict, explain it and
  propose a documented change for approval.
- Do not expand a task into unrelated cleanup or redesign.
- Fix directly related defects when necessary for a safe, complete implementation; explain
  why they are in scope.
- Keep future ideas separate from the approved task.

## 8. Engineering Workflow

Use this workflow for meaningful changes. Keep simple tasks lightweight.

### Step 1 — Understand

- Define the expected behavior in testable terms.
- Inspect the existing implementation and related tests.
- Identify constraints, affected layers, failure cases, and acceptance criteria.
- Ask one focused question if a missing decision blocks safe implementation.

### Step 2 — Plan

- For non-trivial work, create a short plan with the files/layers involved and how it will
  be verified.
- Prefer the smallest change that fully solves the problem.
- Identify data migration, compatibility, security, and recovery needs before coding.
- Do not spend time writing a large plan for a trivial change.

### Step 3 — Implement

- Follow existing naming, formatting, state-management, and dependency patterns.
- Write or update tests for changed behavior.
- Use Test-Driven Development when practical: add a failing test, make it pass, then
  improve the design without changing behavior.
- Keep methods and classes focused.
- Avoid speculative abstractions and unrelated refactoring.
- Do not add a dependency when existing project tools can solve the problem.

### Step 4 — Verify

- Run targeted tests during development.
- Run `flutter analyze`.
- Run `flutter test --reporter=compact` for meaningful application changes when possible.
- Run relevant build or platform checks when the change affects them.
- Review failures; do not hide, skip, or weaken tests just to get a green result.
- Check `git diff --check`.
- Inspect the complete diff for accidental, generated, unrelated, or sensitive files.

### Step 5 — Review

Review the change as a maintainer would:

- Does it meet the request and acceptance criteria?
- Does it follow the architecture and data ownership rules?
- Are errors, cancellation, retries, and partial failures safe?
- Are permissions and approvals preserved?
- Are tests meaningful and do they cover edge cases?
- Could the change break existing behavior or stored data?
- Is there a smaller, clearer implementation?
- Are documentation and changelog updates required?
Fix issues found before opening a PR. Do not claim an independent review took place unless
a separate reviewer actually performed it.

### Step 6 — Deliver

- Summarize what changed and why.
- List important files changed.
- Report exact checks run and their outcomes.
- State limitations and remaining risks.
- Link the PR when one was created.
- Do not claim a commit, push, PR, or merge succeeded until the relevant tool or GitHub
  state confirms it.

## 9. Testing Rules

- Add tests for new behavior and bug fixes.
- Prefer focused unit tests for pure logic and service behavior.
- Add integration tests when multiple layers or permissions interact.
- Test denial, cancellation, invalid input, missing data, and failure paths where relevant.
- Avoid tests that only repeat implementation details.
- Keep tests deterministic; avoid real network calls unless the test is specifically
  designed for an external integration.
- Do not delete or weaken a test merely because it exposes a defect.
- Do not treat a successful analyzer run as proof that runtime behavior works.
- Do not treat a successful build as proof that a feature works on a real device.
- Clearly report device/emulator checks that were not possible.

## 10. Security, Privacy, and User Control

- Never commit API keys, passwords, tokens, private certificates, or personal secrets.
- Never print or copy secrets into logs, reports, tests, or generated documentation.
- Validate untrusted input at the correct boundary.
- Use least privilege for tools, filesystem access, network access, and stored data.
- Preserve the app's permission and approval policy.
- Do not bypass user approval, audit records, or safety checks for convenience.
- Treat personal notes, schedules, finance data, and memory as sensitive user data.
- Avoid sending personal data to external services unless the feature and user permission
  explicitly allow it.
- Do not add analytics, telemetry, or remote data collection without approval.
- Do not hardcode secrets into source code.
- Report security concerns clearly; do not silently accept a risky workaround.

## 11. Reliability, Failure, and Resource Management

Consider more than the happy path. For relevant changes, check:

- Network unavailable, timeout, rate limits, and server errors.
- Invalid, empty, partial, or stale responses.
- Database errors, transaction rollback, and migration failure.
- App restart, process interruption, and task recovery.
- Duplicate requests and safe retry behavior.
- Cancellation and permission denial.
- Resource cleanup and lifecycle changes.
- Data consistency when only part of an operation succeeds.
Additional rules:

- Handle errors explicitly; never silently ignore important errors.
- Provide useful error messages and preserve diagnostic information.
- Validate inputs and handle missing or invalid data safely.
- Fail safely when an operation cannot be completed.
- Avoid unnecessary background processes and memory allocations.
- Release resources when they are no longer needed.
- Avoid duplicate processing and blocking the main UI thread.
- Use asynchronous operations for suitable long-running tasks.
- Consider target hardware limitations.
- Optimize only when there is a clear need or measurable benefit.
- Retries must be safe and bounded. Never automatically repeat a consequential action
  unless the operation is known to be safe to repeat or has an idempotency mechanism.
- Preserve existing recovery records, journals, snapshots, stashes, patches, and worktrees
  unless the user explicitly authorizes changing them.

## 12. Code Style and Dependencies

- Write clear Dart code that follows the repository's formatter, lints, and conventions.
- Use descriptive names and small, focused methods.
- Prefer explicit, understandable control flow.
- Comment why complex or non-obvious behavior exists; do not narrate obvious code.
- Keep files focused. Treat any line-count target as a warning signal, not a reason to
  split code into meaningless fragments.
- Prefer existing dependencies and platform APIs.
Before adding or updating a dependency:

1. Check the latest stable version using official documentation or the official package
   registry.
2. Avoid deprecated or discontinued packages.
3. Check compatibility with the project's framework, language version, and target
   platforms.
4. Prefer stable releases; avoid beta, alpha, development, or experimental versions unless
   explicitly approved.
5. Check maintenance status and license where relevant.
6. Check whether an existing package already provides the required feature.
7. Briefly explain why a new dependency is needed.
8. Run available dependency checks and relevant tests after installation.
Do not update all dependencies blindly or replace working packages without a good reason.
If no suitable stable package exists, explain the options before proceeding.

## 13. Versioning Rules

- Use Semantic Versioning when appropriate.
- Follow the project's existing versioning instructions.
- Distinguish development identifiers from release versions.
- Do not increase release versions for every commit.
- Use consistent development identifiers when the project requires them.
- Never invent version numbers; check the existing history and project rules.
- Do not change application version files unless the task requires it.

## 14. Git and Pull Request Rules

Before Git operations:

- Run `git status` and inspect the current branch and HEAD.
- Preserve all pre-existing user changes.
- Use a focused branch for each independent task.
- Stage only files related to the task.
- Review staged changes before committing.
Never:

- Run destructive cleanup or reset commands on work you did not create.
- Delete unknown files, worktrees, stashes, patches, or recovery snapshots.
- Force-push or rewrite shared history.
- Amend published commits.
- Commit secrets, local environment files, build outputs, or unrelated changes.
- Merge a pull request without the required approval.
For a PR:

- Keep the diff focused and reviewable.
- Format PR titles as `<type>(<area>): <summary>`, using the standard prefix types
  listed in `README.md` (`feat`, `fix`, `docs`, `refactor`, `test`, or `chore`).
  Example: `fix(chat): block ambiguous intent execution`.
- Include a clear summary, reason, test evidence, and known limitations.
- Check CI status, review comments, mergeability, and the final diff.
- Address blocking findings before requesting approval.
- Treat automated checks as evidence, not as a replacement for required review and
  approval.
- After an approved merge, verify the merge commit and updated target branch.

## 15. Collaboration Rules

- Keep ownership of tasks, features, and files clear.
- Divide work into independent tasks when practical.
- Agree on shared interfaces and contracts before starting dependent work.
- Avoid simultaneous edits to the same files.
- Communicate before changing shared interfaces, data models, or other contracts.
- Protect existing work and avoid overwriting changes made by others.
- Coordinate work that crosses feature or module boundaries.
- Keep pull requests focused, reviewable, and clear about dependencies.
- Review contributions objectively against requirements, architecture, tests, and project
  rules.
- Resolve conflicting changes by reviewing both versions and preserving valid work;
  never choose one side blindly.

## 16. Documentation and Project History

Keep documentation accurate and consistent with actual behavior.

- Update relevant architecture or feature documentation when behavior or design changes.
- Update `README.md` only when user-facing setup, features, or project usage changes.
- Follow the existing structure of `docs/`.
- Keep `docs/roadmap/PROJECT_MILESTONES.md` aligned with approved roadmap decisions.
- Keep shared documentation consistent and coordinate changes when multiple tasks affect
  the same document.
- Do not add temporary task progress, current branch details, PR numbers, commit hashes,
  session notes, or unfinished work reports to this permanent instruction file.

### Changelog rules

When a meaningful change requires a changelog entry:

- Follow the existing `CHANGELOG.md` format and versioning method.
- Add new entries at the top.
- Treat the changelog as append-only.
- Previous entries are permanent historical records.
- Never rewrite, summarize, reorder, or remove historical entries.
- Never silently correct an old entry; raise a proposed correction for review.
- Do not record every tiny code edit.
- Never claim a test passed if it was not performed.
- Keep development version identifiers distinct from release versions where the project
  requires that distinction.
- Do not invent a changelog or versioning format if the project has not established one;
  confirm the approach before introducing it.

## 17. Superpowers and Ponytail Skills

Use installed skills when they are available and relevant. Do not assume a skill is active
just because a folder exists; verify that the current agent and editor can discover it.

### Superpowers

Use the relevant Superpowers workflow for:

- Brainstorming and design when requirements or approaches are unclear.
- Planning non-trivial implementation.
- Test-Driven Development.
- Systematic debugging and root-cause analysis.
- Code review.
- Parallel work only when tasks are truly independent and the environment supports it.
- Safe branch and PR completion.
Do not invoke every skill for every task. Choose only the skills that fit the work.

### Ponytail

Use Ponytail to keep the solution small and direct:

- Prefer the smallest correct change.
- Avoid unnecessary layers, abstractions, dependencies, and configuration.
- Do not refactor unrelated code.
- Remove complexity only when it is safe and within scope.
- Keep the result easy to read and maintain.
If either skill is unavailable, continue with the equivalent careful workflow, and report the
missing skill only when it affects the task. Never claim to have used a skill that was not
available or read.

## 18. Definition of Done

A task is done only when all applicable conditions are met:

- The requested behavior is implemented.
- Existing architecture and security rules are preserved.
- Relevant tests are added or updated.
- Required analysis, tests, and builds have been run and their results recorded.
- The final diff has been reviewed and is limited to the task.
- Required documentation and changelog updates are complete.
- Known limitations and untested areas are stated.
- Any required PR is created and its checks are reported.
- Required approval is obtained before merging.
- After an approved merge, the target branch is checked and the merge is verified.
If one or more conditions cannot be met, report the task as partially complete and name
the remaining work. Do not mark it complete by assumption.

## 19. Communication

Use clear, direct language. Keep reports short but complete.

A delivery report should state:

1. What was changed and why.
2. Important files changed.
3. Tests, analysis, and builds actually run, with exact outcomes.
4. PR and merge status, if applicable.
5. Known limitations, risks, or work not verified.
Do not bury failures or uncertainty. Do not repeat large logs when a short summary and
the relevant error are enough.

## 20. Efficient AI Development

- Inspect only the files and documentation needed for the task.
- Avoid repeatedly reading entire documents without a reason.
- Reuse existing implementations.
- Avoid unnecessary planning for simple tasks.
- Avoid repeated reviews without a clear reason.
- Avoid redundant reports.
- Complete requested work instead of stopping at a proposed plan.
- Report actual results and limitations.
- Never invent successful tool, test, or Git operations.

## 21. Definition of the Project's Working Standard

Build software that is easy to understand, navigate, maintain, and test; efficient with
resources; reliable in actual use; and respectful of user data and user control.

**Think before creating. Inspect before modifying. Preserve what works. Keep changes
focused. Test before reporting success.**
