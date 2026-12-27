## 1. Executive summary

I audited the requested worktree, /root/.codex/worktrees/b82e/latentspace-app. No source or documentation changes were made during this audit. I did not find Pasted text.txt; findings below are based on repository code, tests, Git state, and the official model/runtime references.

The existing architecture already has a single InferenceCoordinator, an AgentRunner execution loop, prompt budgeting, application knowledge retrieval, and an Android WorkManager model download. Those are foundations to keep. The likely slow-start work is split between two different experiences:

- First Flutter frame/Home availability: main() waits for database recovery, time-zone lookup (up to two seconds), and settings loading before calling runApp(). These are confirmed pre-frame waits, but their individual durations have not been measured.
- Assistant readiness on later launches: the lifecycle manager hashes the entire 2.48 GB model on every launch before loading it, then loads the native engine. These happen after runApp(), but can delay assistant readiness and may cause UI jank during hashing. LiteRT-LM also documents that engine initialization can take significant time, sometimes up to ten seconds, and recommends a background thread. LiteRT-LM Android guide

The reported 4–7 seconds cannot be attributed to any one phase without instrumentation. Model work does not block the main() call to runApp(), but integrity verification is a strong candidate if “startup” means when Chat and Agent are ready.

The Git worktree already contains substantial, uncommitted model lifecycle work. I preserved it and treated it as the state under audit.

## 2. Repository and artifact state

- Branch: feature/model-installation-lifecycle
- HEAD/base: d7880d95231c9d9a2bb1488c9e7eb53fd11d39d1, matching origin/main
- Latest commit: feat(ai): M7-T7 Application Awareness and Inference Budgeting (#131)
- M7-T7: marked complete in the roadmap.
- Working tree: contains modified files, deletions, and untracked lifecycle files/tests. The three importer files listed below are already deleted in this uncommitted worktree. Nothing was reset, staged, or overwritten.

The supplied artifact configuration uses gemma-4-E2B-it.litertlm from litert-community/gemma-4-E2B-it-litert-lm, pinned to revision ee5aff3ceb300961612fa38b314dd4ff8dfabea0, with size 2,481,831,936 bytes and SHA-256 3bbd6af6e175fec302cf1a0ebbbf13a0dd15a446215e20abec980042d9f27415. The official Hugging Face artifact page reports the same checksum and a 2.48 GB artifact; its repository identifies Apache-2.0 licensing. The commit history for the pinned revision records function-calling metadata support. Artifact file and checksum, repository commit history, Google Gemma 4 documentation

The download URL in code is revision-pinned. Retain the upstream license and required notices in app distribution materials.

Dependency versions inspected: Flutter 3.50.1 / Dart 3.14.0, Riverpod ^3.5.0, Drift ^2.35.4, WorkManager 2.12.0, LiteRT-LM 0.19.1.

## 3. File-by-file classification

Rows group files with the same responsibility and impact. Every path listed in a row shares that row’s description and recommendation.

### Startup, readiness, and model installation

| Category | Files | Responsibility, use, impact, recommendation and removal risk |
|---|---|---|
| REFACTOR | lib/main.dart, lib/app.dart | main.dart performs awaited startup work before runApp(); app.dart builds the root app and ModelInstallationGate. Both are runtime-critical. Move nonessential waits off the first-frame path while keeping recovery and settings behavior correct. Changing this carelessly can expose stale preferences, un-recovered tasks, or incorrect time-zone behavior. |
| KEEP | lib/core/ai/runtime/model_lifecycle/model_artifact_config.dart, model_download_service.dart, model_integrity_verifier.dart, model_lifecycle_manager.dart, model_lifecycle_state.dart | Fixed artifact metadata, background download interface, SHA-256 verification, orchestration, and observable readiness. These are runtime-critical but do not synchronously block runApp(). Keep lifecycle ownership here; profile the full-file hash and WorkManager handoff before changing them. Removing or bypassing verification risks loading a corrupt artifact. |
| KEEP | lib/features/model_installation/pages/model_installation_gate.dart and lib/features/model_installation/ | Root gate shows startup state, installation progress/errors, and the application shell. It is runtime UI, not a model-loading owner. Keep it observing lifecycle state. It should not become a second download or inference coordinator. |
| KEEP | android/app/src/main/kotlin/com/latentspace/app/ModelDownloadWorker.kt, ModelDownloadChannelHandler.kt, ModelDownloadNotification.kt | Worker performs resumable download to app-private temporary storage; channel handler starts/observes unique WorkManager work and checks paths/storage; notification reports background progress. Runtime-essential for current install behavior. They do not block the first Flutter frame, though state calls can delay lifecycle transitions. Do not remove or replace with a screen-owned Dart download. |
| KEEP | android/app/src/main/kotlin/com/latentspace/app/MainActivity.kt, android/app/src/main/AndroidManifest.xml, android/app/build.gradle.kts | Registers inference and download channels, tracks foreground/background notification visibility, declares platform configuration, and pins native dependencies. Startup-critical at Android/Flutter embedding level, but does not initialize the LiteRT engine in configureFlutterEngine. Preserve registration and platform contracts. |
| DEFER | lib/core/database/tables/local_models_table.dart, lib/core/database/daos/model_dao.dart, lib/core/database/daos/model_dao.g.dart, lib/core/database/repositories/model_repository.dart, and their AppDatabase/provider references | Legacy model metadata persistence. It does not appear to be the active lifecycle owner now; the lifecycle uses the fixed file path and WorkManager. The table and generated Drift code remain part of schema compatibility. Do not delete or migrate them as part of prompt/startup cleanup without a separate database compatibility decision. |

### Inference, message routing, prompts, and application knowledge

| Category | Files | Responsibility, use, impact, recommendation and removal risk |
|---|---|---|
| KEEP | lib/core/ai/runtime/inference_coordinator.dart, lib/core/ai/runtime/interfaces/inference_engine.dart, lib/core/ai/runtime/inference_failure.dart | Shared authoritative model-loading, generation queue, cancellation, readiness guard, and failure mapping. Chat and Agent use the coordinator. Keep as the only inference owner; extend its protocol for typed tool-call turns rather than adding another coordinator. |
| REFACTOR | lib/core/ai/runtime/engines/litert/litert_engine.dart, android/app/src/main/kotlin/com/latentspace/app/InferenceChannelHandler.kt | Existing native bridge loads one engine, streams text, cancels, and closes it. It currently exposes only string prompt/text-stream operations, so it cannot return structured tool calls to Dart. It also closes and recreates the native Conversation after each turn. Keep one engine and add a typed/manual tool-call transport; changing lifecycle handling risks cancellation and native resource regressions. |
| REFACTOR | lib/features/chat/controllers/chat_controller.dart, lib/features/chat/models/chat_state.dart, lib/features/chat/services/assistant_intent.dart, assistant_intent_router.dart, chat_prompt_builder.dart | Chat controller persists messages, retrieves context/memory/knowledge, runs intent classification, routes actionable requests to AgentCoordinator, and streams fallback chat. The intent schema also carries user-facing response/clarification state. Current ordinary chat is usually one classifier call whose JSON includes the response; safe fallback can make a second generation through ChatPromptBuilder. Actionable chat adds Agent understanding and execution calls. Adapt these pieces into a single native conversation/tool-call flow; keep clarification state until its UI behavior is covered. Removal now risks breaking fallback, ambiguity handling, and task handoff. |
| REFACTOR | lib/core/ai/agent/agent_prompt_builder.dart, agent_tool_prompt_formatter.dart | Builds understanding and execution prompts, formats detailed or compact descriptions for the full registry, and includes budgeted observations/context. Runtime prompt size and repeated formatting matter to prefill latency and KV use. Adapt to inspectDomain so full schemas are supplied only for requested domains; do not remove the safety and compaction behavior. |
| KEEP / REFACTOR | lib/core/ai/application_knowledge/application_knowledge_models.dart, application_knowledge_catalog.dart, application_knowledge_retriever.dart | Curated app directory, destinations, domains, operations, limitations, and bounded relevant knowledge. Used by chat, Agent prompts, and navigation. It is static CPU work, not a database startup cost. Keep its verified descriptions, but expose a small global directory and return detailed domain schemas through inspectDomain; otherwise catalog detail and tool schemas can overlap in prompts. |
| KEEP | lib/core/ai/runtime/budget/inference_input_budget.dart, inference_budget_policy.dart, inference_token_estimator.dart | Shared prompt-section trimming/compaction and coordinator hard guard, used by chat and Agent. Directly affects prompt size, first-token latency, and KV usage. Keep and extend to cover typed tool messages. The estimator is approximate, so budget success is not a runtime benchmark. |
| KEEP | lib/core/memory/memory_retriever.dart, memory_models.dart, memory services used by the retriever | Bounded, sensitivity-filtered memory retrieval for prompts. Runtime and DB work before generation; keep safety gates. Actionable chat can retrieve once during preflight and again when AgentRunner starts because the retrieved result is not passed across the handoff. Measure and consider sharing that already-scoped snapshot without changing authorization. |

### Agent lifecycle and registered domain tools

| Category | Files | Responsibility, use, impact, recommendation and removal risk |
|---|---|---|
| KEEP | lib/core/ai/agent/agent_coordinator.dart, agent_runner.dart, agent_runner_models.dart, agent_response.dart, agent_status.dart, cancellation_manager.dart | Task orchestration, user understanding confirmation, bounded execution loop, parse/retry policy, cancellation, task state and outcomes. These are the single Agent execution path. Keep them authoritative and adapt their model boundary to native typed calls. Do not introduce another loop or let native automatic execution bypass them. |
| KEEP / REFACTOR | lib/core/ai/agent/tools/agent_tool.dart, tool_registry.dart, tool_registry_factory.dart, tool_executor.dart, tool_arguments.dart, tool_permissions.dart, tool_cancellation.dart, tool_exceptions.dart, tool_outcome.dart, tool_reversibility.dart | Registry, availability filtering, validation, policy/approval, cancellation, safe results and reversibility. Runtime-critical security and execution infrastructure. inspectDomain should read this registry/catalog; executeAction must resolve and execute through these components. Do not replace them with a direct Kotlin action dispatcher. |
| KEEP | lib/core/ai/agent/tools/filesystem/ — create_file_tool.dart, edit_file_tool.dart, organize_files_tool.dart, read_file_tool.dart, search_files_tool.dart, filesystem_tool_support.dart, filesystem_tools.dart | Workspace filesystem capabilities, snapshots/journaling, path safety, cancellation and reversibility. They are registry-available only in the appropriate environment. Keep even if the compact global directory excludes them; the new gateway must preserve availability and approval checks. |
| KEEP | lib/core/ai/agent/tools/notes/ — create_note_tool.dart, delete_note_tool.dart, list_notes_tool.dart, notes_tool_support.dart, notes_tools.dart, read_note_tool.dart, search_notes_tool.dart, update_note_tool.dart | Notes read/write adapters and bounded output handling. Runtime task tools; retain and expose through domain inspection. |
| KEEP | lib/core/ai/agent/tools/finance/ — create_budget_tool.dart, create_category_tool.dart, create_transaction_tool.dart, delete_budget_tool.dart, delete_category_tool.dart, delete_transaction_tool.dart, finance_tool_support.dart, finance_tools.dart, list_budgets_tool.dart, list_finance_categories_tool.dart, list_transactions_tool.dart, summarize_spending_tool.dart, update_budget_tool.dart, update_category_tool.dart, update_transaction_tool.dart | Finance domain actions and schemas. Runtime task tools; retain validation, service ownership, permission risk, and output bounds. |
| KEEP | lib/core/ai/agent/tools/memory/ — correct_memory_tool.dart, delete_memory_tool.dart, list_memories_tool.dart, memory_tool_support.dart, memory_tools.dart, read_memory_tool.dart, save_memory_tool.dart | Memory domain actions with sensitivity and result policy. Runtime task tools; retain. |
| KEEP | lib/core/ai/agent/tools/research/ — read_webpage_tool.dart, research_tool_support.dart, research_tools.dart, web_search_tool.dart | External research actions with network/address policy and bounded results. Runtime task tools; retain risk and permissions. |
| KEEP | lib/core/ai/agent/tools/scheduling/ — complete_todo_tool.dart, create_event_tool.dart, create_reminder_tool.dart, create_todo_tool.dart, delete_event_tool.dart, delete_reminder_tool.dart, delete_todo_tool.dart, list_upcoming_tool.dart, read_event_tool.dart, read_reminder_tool.dart, read_todo_tool.dart, scheduling_tool_support.dart, scheduling_tools.dart, update_event_tool.dart, update_reminder_tool.dart, update_todo_tool.dart | Scheduling actions and notification coordination. Runtime task tools; retain side-effect reversibility and reminder behavior. |
| KEEP | lib/core/ai/agent/tools/navigation/open_app_destination_tool.dart | Validates and opens supported app destinations. Runtime tool; retain current destination validation and do not treat navigation as action permission. |

### Supporting data, services, UI and verification files

| Category | Files | Responsibility, use, impact, recommendation and removal risk |
|---|---|---|
| KEEP | lib/core/services/service_providers.dart, agent_workspace_providers.dart, agent_workspace_bootstrap.dart, agent_workspace.dart; lib/core/navigation/app_navigation_gateway.dart | Riverpod composition for inference, lifecycle, tools, app services and workspace; navigation context used by application knowledge. Tool registry/services are mostly created on demand, not all at process startup. Keep one composition root; avoid making all tools eager during shell construction. |
| KEEP | lib/core/services/recovery_service.dart, task_closeout.dart; lib/core/cancellation/; lib/core/reversal/; lib/core/filesystem/ | Recovery, cancellation cleanup, journal/reversal, filesystem snapshots and task safety. Task execution and startup recovery depend on these. No model prompt benefit from deleting them; removal risks user data or reversibility. |
| KEEP | lib/core/database/app_database.dart, app_database.g.dart, conversation/agent task/event/tool-call DAOs and repositories, settings_repository.dart, plus agent_tasks_table.dart, agent_events_table.dart, agent_tool_calls_table.dart, conversations_table.dart, conversation_messages_table.dart, domain_action_journal_table.dart, file_snapshots_table.dart, task_artifacts_table.dart, workspaces_table.dart, app_settings_table.dart | Conversation persistence, task state, tool audit, approvals/recovery, workspace and settings. These are required by the current architecture. DB initialization is relevant to first-frame delay; generated files are required by Drift and are not unused. |
| KEEP | lib/core/notes/, core/finance/, core/scheduling/, core/research/, core/memory/, and their DAOs/tables | Domain services and storage used by registered tools and app features. They may be instantiated when a tool registry is created, but do not load the model or add prompt text by themselves. Keep domain/service boundaries. |
| KEEP | lib/features/shell/widgets/assistant_composer.dart, assistant_overlay.dart, draggable_chat_sheet.dart; lib/features/chat/widgets/agent_task_start_dialog.dart, chat_activity_card.dart, chat_message_bubble.dart; lib/features/agent/ session models/widgets | Message entry, task confirmation/permission UX, streamed output and task progress. The global overlay is built with the root UI and can contribute widget/provider work; it is not inference work until a message is sent. Keep user-facing safety confirmations. |
| KEEP | test/core/ai/runtime/model_lifecycle/, test/features/model_installation/, test/core/ai/runtime/inference_coordinator_test.dart, litert_engine_test.dart, test/core/ai/agent/, test/features/chat/ | Focused tests for lifecycle, coordinator, routing, execution, permissions, cancellation and UI. Required to protect current behavior during future refactoring. Do not remove tests just because the model-call protocol changes. |
| KEEP / UPDATE | docs/architecture/AI_RUNTIME_DESIGN.md, APPLICATION_ARCHITECTURE.md, C4_UNIFIED_ASSISTANT.md, PHASE_A_FOUNDATION.md, docs/roadmap/PROJECT_MILESTONES.md, README.md, CHANGELOG.md, docs/superpowers/plans/2026-12-27-model-installation-lifecycle.md | Architecture, roadmap, usage, history and the current uncommitted lifecycle plan. Keep history append-only; update active architecture/docs only after implementation is approved. The plan and other uncommitted changes must be preserved. |

### Files confirmed removed in this worktree

These are already deleted in the current uncommitted diff, so they are not additional cleanup recommendations:

- android/app/src/main/kotlin/com/latentspace/app/ModelImportChannelHandler.kt
- lib/core/ai/runtime/model_manager/model_file_manager.dart
- lib/core/ai/runtime/model_manager/model_descriptor.dart

The SAF importer channel is no longer registered by MainActivity. I found no remaining production references to those channels in the active implementation. The Drift model metadata table/DAO remain a separate compatibility question and are classified DEFER, not safe to delete.

## 4. Proposed LLM architecture

The LiteRT-LM 0.19.1 dependency is pinned in Gradle. I inspected the cached AAR signatures: its ConversationConfig has tools and automaticToolCalling, and the types include tool calls and tool responses. Google’s Kotlin guide describes the same manual mode: with automatic tool calling disabled, the model returns calls and the application executes them. LiteRT-LM manual tool-calling guide

Recommended direction:

1. Keep a small global application directory in the model’s system instruction.
2. Register exactly inspectDomain(domain) and executeAction(domain, action, params) with LiteRT-LM.
3. Implement inspectDomain as a read-only lookup against the app’s curated catalog and currently available ToolRegistry; return only the requested domain’s descriptions and schemas.
4. Set automaticToolCalling = false. Native must return tool-call events to Dart. It must not execute actions in Kotlin.
5. Route executeAction through the existing registry, argument validator, ToolExecutor, permission policy, user approval callback, cancellation manager, audit persistence, and reversal/journaling path.
6. Adapt InferenceEngine/InferenceCoordinator to carry typed tool-call and tool-response turns. Keep the same engine and coordinator, and preserve a single AgentRunner.
7. Replace or adapt intent preflight only after the model-call/approval path is designed end to end. The classifier currently owns conversational answers and ambiguity handling; Agent tasks separately require user understanding confirmation. The first native tool call cannot be treated as permission or silently bypass that confirmation.

There is a strong signal that the pinned Gemma artifact supports function calling: its revision history records supports_function_calling: true. That supports feasibility, but the app still needs tests for actual tool-call shapes, malformed arguments, multiple calls, cancellation, and conversation continuation. It is not evidence that permission enforcement is safe by itself.

### Current versus proposed model calls

- Ordinary Chat: usually one intent/classify-and-answer call. If the classifier falls back or lacks a usable response, Chat builds a second prompt and calls inference again.
- Automatic action through Chat: intent call, Agent understanding call, then one or more execution-loop calls. Corrections and parse retries can add turns; execution is bounded by the runner’s step limit.
- Explicit Agent Task: skips Chat intent preflight, then uses the Agent understanding step and execution loop.

A native tool-call flow can remove the separate intent preflight for ordinary routing, but it does not automatically remove the Agent understanding confirmation or the existing execution loop. Model-call counts after refactoring should be specified and measured rather than assumed.

## 5. Startup timeline and performance findings

### Actual startup sequence

1. Android starts MainActivity; Flutter engine/plugin setup runs and native channels are registered. InferenceChannelHandler does not create LiteRT Engine here.
2. Dart main() calls WidgetsFlutterBinding.ensureInitialized() and constructs a lazy AppDatabase.
3. Before runApp(): RecoveryService.recoverInterruptedTasks() runs. Its first database query triggers lazy database open and may run migrations; recovery then updates orphaned active tasks.
4. Before runApp(): time-zone lookup crosses a platform channel and is capped at two seconds. Time-zone database initialization can add CPU work.
5. Notification service objects are created.
6. Before runApp(): preferences are loaded through a database query.
7. runApp() is called; Flutter can render its first frame.
8. The root gate watches the lifecycle provider. Its manager starts with unawaited(initialize()), so model path checks, WorkManager state queries, hash verification, and native load happen after root build has begun.
9. If an installed model is being verified or loaded, keepAppVisible lets the app shell appear; coordinator readiness still rejects inference until the model is loaded. If no model exists, the installation screen appears and WorkManager performs the download.
10. Notification initialization/reconciliation is launched after runApp() and is not awaited by main().

Confirmed blockers before first frame: task recovery/database work, time-zone application (up to 2 seconds), and saved-preference loading. Their durations are not known. Model hash and engine load are not awaited before runApp(), although they delay Chat/Agent readiness.

### Confirmed versus unmeasured performance concerns

- Confirmed: installed-model verification reads and hashes the full expected 2.48 GB file on each process launch. This is file I/O plus Dart-side hashing; it can delay readiness and potentially contend with Flutter frames.
- Confirmed: native Engine.initialize() runs on the native worker thread, not the UI thread. It is not a first-frame blocker but can dominate assistant-ready time.
- Confirmed: the native bridge recreates its Conversation after every generation and the Dart prompt paths provide conversation context explicitly. This costs some native setup and prevents an in-place manual tool-response round trip without bridge changes. The model engine itself is not duplicated.
- Confirmed: memory retrieval is run in Chat preflight and again when an automatic Agent task begins. That is duplicate retrieval work on the actionable path.
- Confirmed: Agent prompts rebuild tool formatting/schema and observations each step. The input-budget planner can compact optional content and observations, but the tool list still represents the full registry rather than a lazily inspected domain.
- Confirmed: Chat, Agent and coordinator have input budgeting. The token estimator is model-independent and approximate; no actual runtime tokenization or latency result was measured here.
- Not established: duplicate native model instances, repeated database initialization, unbounded tool output in every domain, or a specific eager Riverpod graph causing the reported 4–7 seconds.
- Not established: which phase accounts for the reported startup time, or any expected speedup from proposed changes.
- Removing small Dart/Kotlin source files alone is unlikely to materially change runtime performance. APK-size benefit would depend on reachability and shrinker behavior; the native LiteRT AAR and bundled runtime are much larger contributors.

### Measurement plan

Use monotonic phase timings: Dart Stopwatch and Android SystemClock.elapsedRealtimeNanos(). Record process/Activity start, Flutter first frame, first shell-interactive frame, database open/migration, recovery, time-zone lookup, settings load, lifecycle path check, WorkManager query, model hash, native engine initialization, and model-ready time. Use Android system tracing/Perfetto or an equivalent startup trace to distinguish process-to-frame cost from work after the frame. Keep logs to phase names and durations; do not log prompts, messages, memory contents, paths, or model inputs.

Compare cold start, warm start, installed model, interrupted download, and a fresh process that must load the model again. A device/build trace is needed to produce reliable numbers; it was not run in this audit.

## 6. Recommended optimization order

| Order | Improvement | Expected impact | Effort / risk | Dependency |
|---|---|---|---|---|
| 1 | Add monotonic startup/lifecycle phase timings and capture traces | High diagnostic value; no claimed speedup | Low effort, low risk | None; device trace for measurements |
| 2 | Reduce pre-runApp() waits while preserving recovery, preferences, and time-zone correctness | Potentially high first-frame impact | Medium effort, medium correctness risk | Baseline phase timings |
| 3 | Keep full integrity verification off the UI isolate and measure its readiness cost | High UI-responsiveness impact; hash duration may remain | Low/medium effort, medium implementation risk | Lifecycle tests and device I/O trace |
| 4 | Defer unvisited shell-page provider/data work while preserving navigation state | Possible first-frame and DB-contention improvement | Medium effort, medium UI-state risk | Provider/frame trace |
| 5 | Avoid duplicate memory retrieval on Chat-to-Agent handoff | Small to medium message-start improvement | Low/medium effort, low-to-medium data-scope risk | Safe snapshot handoff contract |
| 6 | Prototype the two manual native gateway functions through the existing coordinator/runner | Potentially reduces routine chat model calls and prompt schema size | High effort, high safety/integration risk | Typed native protocol; preserve approvals/audit/cancellation |
| 7 | Use inspected domain schemas rather than formatting all tool schemas on every Agent turn | Potential prompt/prefill and maintainability improvement | Medium/high effort, medium routing risk | Gateway prototype and tests |

## 7. Removal list

No additional file is confirmed safe to remove from this audit. The importer files in the previous section are already deleted in the current worktree. Do not remove the remaining model metadata table/DAO/generated schema files without a separate migration-compatibility review.

## 8. Deferred items

- LocalModels table, DAO, repository, provider, and generated schema: runtime usage appears legacy, but schema and upgrade compatibility need a dedicated decision.
- AssistantIntentRouter, assistant_intent.dart, and ChatPromptBuilder: could be consolidated after the native typed-call protocol preserves conversational answers, ambiguity, corrections, and safe fallback.
- AgentPromptBuilder and AgentToolPromptFormatter: retain safety, budgeting, and compact observation behavior; change how detailed domain schemas are supplied only after the gateway flow is defined.
- Native manual tool-call streaming and continuation: current inference interface carries text only; design how tool responses return to the same native conversation while AgentRunner remains the only execution loop.
- Startup optimization claims: need device measurements before deciding whether to cache verification, change recovery sequencing, or alter shell page initialization. Skipping re-hashing would trade integrity assurance for readiness time and needs an explicit safety decision.
- Model-call support: the pinned artifact advertises function-call metadata, but actual Gemma 4 E2B tool-call output and the app’s end-to-end manual flow still need focused tests.

## 9. Verification results

- Repository status, branch, HEAD and recent history inspected.
- Source references and caller paths inspected, including providers, native channels, tool registry/executor, database and tests.
- LiteRT-LM 0.19.1 dependency confirmed; cached API signatures inspected.
- Official Google and Hugging Face artifact/runtime references checked.
- flutter analyze: passed, no issues.
- git diff --check: passed.
- Focused tests: not run; this was a read-only architecture audit.
- Full test suite, Android build, emulator/device test and startup benchmark: not run.

## 10. Implementation roadmap

1. Add opt-in/low-noise monotonic startup phase instrumentation; capture device baselines before changing startup sequencing.
2. Optimize pre-frame initialization and defer nonessential shell queries, with focused startup/provider tests.
3. Move or isolate full model verification from UI-frame execution; retain exact integrity checks and test installed/corrupted/interrupted cases.
4. Share bounded memory retrieval results across the Chat-to-Agent handoff, with scope/sensitivity regression tests.
5. Design and test typed manual LiteRT tool-call transport on 0.19.1; native returns requests, Dart executes them through existing safety layers.
6. Integrate inspectDomain and executeAction into the existing AgentRunner flow; preserve user understanding confirmation, permission approval, cancellation, audit, and reversibility.
7. Consolidate classifier/chat fallback only after the above flow proves direct conversational answers and safe actions; then update focused tests and active architecture docs.

No cleanup or optimization should start until you approve this plan.