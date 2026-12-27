# M7-T7 Implementation TODO

## Tasks

- [x] **Task 0: Baseline & integration gate** (Verified post-M7-T6 base `65e0ba6`)
- [x] **Task 1: Application knowledge catalog** (`lib/core/ai/application_knowledge/`)
- [x] **Task 2: Centralized inference budget** (`lib/core/ai/runtime/budget/`)
- [x] **Task 3: Current-page awareness and narrow navigation** (`AppNavigationGateway`, `open_app_destination` tool)
- [x] **Task 4: Chat/intent integration** (Knowledge, page context, budget, live progress)
- [x] **Task 5: Agent integration & Tool Compaction** (Budget-aware builder, observation compaction)
    - [x] Implement observation compaction
    - [x] Implement tool spec compaction (`AgentToolPromptFormatter`)
    - [x] Fix regression tests for budget/compaction
- [x] **Task 6: InferenceCoordinator hard guard & failure classification**
- [x] **Task 7: Post-task persisted progress & shared microcopy**
- [ ] **Task 8: Finalization**
    - [in_progress] Update architecture documentation (C4, Runtime, Application)
    - [ ] Update `docs/roadmap/PROJECT_MILESTONES.md`
    - [ ] Update `CHANGELOG.md` (append-only)
    - [ ] Final focused verification across all suites

## Active Regressions / Fixes
(None)
