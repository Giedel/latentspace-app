# LatentSpace Remediation Roadmap Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Complete the 72 approved remediation tasks in dependency order without weakening the local-first architecture or running the full test suite.

**Architecture:** Preserve the existing Riverpod composition, domain services, agent runner/coordinator, SQLite DAOs, and permission system. Add only shared contracts and focused integrations required by each remediation task.

**Tech Stack:** Flutter, Dart, Riverpod, Drift/SQLite, LiteRT, GitHub Actions.

**Spec:** `docs/audits/IMPLEMENTATION_ROADMAP.md`

**Authority:** `docs/audits/FULL_PROJECT_AUDIT.md`, `docs/audits/REMEDIATION_BACKLOG.md`, and every file under `docs/audits/remediation-tasks/`.

## Global Constraints

- Never run the full Flutter test suite.
- Run only focused test files or test names relevant to each task.
- Never claim a task complete until its focused tests pass and its acceptance criteria are checked.
- Never report success from a tool outcome unless persistence and, for mutations, post-write verification are observed.
- Preserve `main` and PR #126; no merge or modification of PR #126.
- Use one dedicated branch or stacked task branches; do not amend published commits.
- Push branches and open focused PRs only after verification.
- Do not invent or mark roadmap milestone IDs complete outside their source criteria.

## Review Focus

- Stale mounted UI after committed external mutations.
- Crash and interrupted tool states that must never appear running or successful.
- Sensitive arguments/results and memory/audit payload exposure.
- Catalog drift, stale route instances, arbitrary navigation, and wrong current-page context.
- Ambiguous destructive requests, permission scope mismatch, and unverified success copy.
- Memory retrieval limits, source links, and deleted-memory exclusion.
- DNS rebinding, redirects, cancelled HTTP work, and resource cleanup.
- Small touch targets, large text, narrow layouts, and provider retry states.
- Migration/foreign-key integrity and status-string validation.
- Runtime-only behavior that may remain blocked by missing device/network/model evidence.

---

## Task 1: DATA-01 Shared data-change notification

- [ ] Read `docs/audits/remediation-tasks/DATA-01-shared-data-change-system.md`.
- [ ] Add a failing focused test for typed post-commit domain-change publication and duplicate delivery.
- [ ] Implement the smallest shared Riverpod-visible domain-change notification abstraction.
- [ ] Run the focused notification test file and inspect the exact output.
- [ ] Commit and record verification.

## Task 2: DATA-02 Connect domain services

- [ ] Read `docs/audits/remediation-tasks/DATA-02-connect-domain-services.md`.
- [ ] Add failing focused tests covering committed Notes, Planner, Finance, and Memory mutations.
- [ ] Publish data-change events only after successful write verification and transaction commit.
- [ ] Explicitly classify read-only operations as no-change.
- [ ] Run focused service tests and commit.

## Task 3: DATA-03 Connect feature providers

- [ ] Read `docs/audits/remediation-tasks/DATA-03-connect-feature-providers.md`.
- [ ] Add failing mounted-provider tests for create/update/delete/restore visibility.
- [ ] Subscribe the Library, Planner, Finance, and Memory read providers to relevant domain changes.
- [ ] Preserve selected months and filters while refreshing only affected providers.
- [ ] Run focused provider/page tests and commit.

## Task 4: DATA-04 Audit remaining features

- [ ] Read `docs/audits/remediation-tasks/DATA-04-audit-other-features.md`.
- [ ] Classify every remaining user-visible feature backed by domain data.
- [ ] Add or reject refresh seams for only confirmed gaps.
- [ ] Run focused tests for changed surfaces and commit.

## Task 5: Recovery and database integrity

- [ ] Execute REC-01, REC-02, REC-03, DB-01, and DB-02 in roadmap order.
- [ ] Start with focused crash/recovery tests and watch them fail before fixes.
- [ ] Reconcile interrupted tasks/tool calls and pending journal outcomes honestly.
- [ ] Add FK and persisted-status validation at repository boundaries.
- [ ] Run focused recovery, journal, migration, and status tests; commit in logical batches.

## Task 6: Security and audit payload

- [ ] Execute SEC-01 and SEC-02 before activity presentation.
- [ ] Redact persisted arguments/results and memory/audit payloads.
- [ ] Implement explicit reversible/irreversible domain mutation contracts.
- [ ] Run focused security and journaling tests; commit.

## Task 7: Agent activity transparency

- [ ] Execute AUDIT-01, AUDIT-02, AUDIT-03, AUDIT-05, and AUDIT-06.
- [ ] Merge presentation logic into one fixed outcome mapper while keeping tool summaries allowlisted.
- [ ] Verify terminal states survive restart and no unknown state renders success.
- [ ] Run focused history/task/widget tests; commit.

## Task 8: DATA-05 Synchronization persistence

- [ ] Read `docs/audits/remediation-tasks/DATA-05-synchronization-persistence-tests.md`.
- [ ] Add mounted-page and persistence integration tests after recovery and notification prerequisites exist.
- [ ] Verify agent writes update mounted screens and database state matches the UI.
- [ ] Run focused integration/widget tests; commit.

## Task 9: AUDIT-04 Record links

- [ ] Read `docs/audits/remediation-tasks/AUDIT-04-link-activities-to-records.md`.
- [ ] Verify successful activity links only to live verified records.
- [ ] Run focused activity/navigation tests and commit.

## Task 10: Application awareness

- [ ] Execute APP-01 through APP-09 in dependency order.
- [ ] Merge APP-03/APP-04 into a catalog element contract.
- [ ] Register static and parameterized routes, controls, current-page context, and discovery/navigation tools.
- [ ] Reject unknown routes and stale route instances.
- [ ] Run focused catalog, route, discovery, navigation, and widget tests; commit in logical batches.

## Task 11: Assistant routing and execution

- [ ] Execute AI-01 through AI-07 in roadmap order.
- [ ] Preserve the existing coordinator/runner and permission system.
- [ ] Improve multilingual and follow-up understanding with focused fixtures.
- [ ] Require typed, verified persisted outcomes for action responses.
- [ ] Run focused routing, tool, and agent integration tests; commit.

## Task 12: Security and performance execution gates

- [ ] Execute SEC-03, SEC-04, RES-01, PERF-01, and PERF-02.
- [ ] Machine-check approval scope against tool calls.
- [ ] Wrap or delimit untrusted search content.
- [ ] Make research DNS/address validation rebind-safe and cancellable.
- [ ] Bound chat and memory context and measure retrieval work.
- [ ] Run focused security, HTTP, context, and retrieval tests; commit.

## Task 13: Shared memory

- [ ] Execute MEM-01 through MEM-07 in dependency order.
- [ ] Keep semantic retrieval a measured spike unless evidence justifies implementation.
- [ ] Add policy-controlled capture, bounded retrieval, source links, and verified update/delete behavior.
- [ ] Run focused memory service/retriever/provider/widget tests; commit.

## Task 14: UI/UX remediation

- [ ] Execute UI-01 through UI-06.
- [ ] Fix stale copy, provider retry states, and touch/accessibility gaps.
- [ ] Add stale refresh and mounted-page regression tests.
- [ ] For backup/export, implement only the confirmed product scope or document the explicit no-feature state.
- [ ] Run focused widget tests; commit.

## Task 15: CI and documentation

- [ ] Execute QA-01 through QA-07 and DOC-01 through DOC-06.
- [ ] Add focused CI workflows for analysis, tests, migrations, agent integration, and Android build.
- [ ] Protect PR branches only with checks that have reproducible local commands.
- [ ] Align README, database, architecture, assistant, roadmap, and changelog evidence with source.
- [ ] Run available workflow validation and focused tests; commit.

## Task 16: Model runtime separate gate

- [ ] Execute RT-01 through RT-06 on a separate implementation change.
- [ ] Do not depend runtime completion on unrelated remediation merges.
- [ ] Add cancellation, SHA-256, recovery, background-load, setup, and physical-procedure coverage.
- [ ] Execute RT-07 only if a physical API 33 device is available.
- [ ] Record any runtime scenario as blocked with exact missing evidence.
- [ ] Run focused runtime tests; commit.

## Task 17: Final verification and review

- [ ] Run only the complete set of focused test files directly affected by this branch, not the full suite.
- [ ] Run `/root/development/flutter/bin/flutter analyze`.
- [ ] Run `git diff --check`.
- [ ] Request a fresh whole-branch code review.
- [ ] Fix Critical and Important findings with RED→GREEN tests.
- [ ] Defer minors with no implementation unless separately approved.
- [ ] Review the complete diff and Git status.
- [ ] Commit final fixes and push the dedicated branch.
- [ ] Open one or more focused PRs; do not merge.
