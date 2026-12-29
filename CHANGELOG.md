# Changelog

## [1.3.0-dev.56] - Finding Expenses by Name

### 1. Date
2026-12-29

### 2. What Changed
- In `DIRECT_CHAT` builds, changing or deleting an expense or income no longer needs an id from the model. It passes the user's words, such as "zebra snack" or "3 pesos yesterday", and the app finds the entry by note, category, amount, or date.
- If several entries fit, or only part of the words fit, the app asks which one with up to five choices. If none fits, it says so. Nothing is changed in either case.
- A finished task shows how long it took, such as "Worked for 1m 3s", instead of "Done · 2 steps". Time spent waiting for a permission answer is not counted.
- A reply that only promises something ("Sure, I will list your transactions.") no longer ends the request: the model is asked once to do it.
- Replies no longer read out the id of a deleted entry or say "soft-deleted".
- The steps line sits close to the assistant's first sentence, with a clear gap before the outcome.

### 3. Why It Changed
- On a device the model picked another expense, or asked the user for an id.

### 4. Files Affected
- Added: `transaction_matcher.dart`, `transaction_matcher_test.dart`.
- Modified: `direct_chat_session.dart`, `finance_service.dart`, `finance_service_transactions.dart`, `agent_tool.dart`, `finance_tool_support.dart`, `update_transaction_tool.dart`, `delete_transaction_tool.dart`, `action_gateway.dart`, `action_session.dart`, `activity_disclosure.dart`, `chat_message_bubble.dart`, `conversation_message_view.dart`, `task_activity.dart`, `message_activity_provider.dart`, `AI_RUNTIME_DESIGN.md`, and related tests.

### 5. Testing
- `flutter analyze`: no issues.
- Finance, chat, permission prompt, and composer tests: 269 passed.
- `test/core/ai/agent`: 566 passed, 29 failed. The same 29 failed before this change.
- On a Realme RMX3085 with a `DIRECT_CHAT` debug build: "Delete my zebra snack expense" asked about the right expense and deleted it; the same request afterwards said it could not be found; the time and spacing showed as described.
- Not checked on the device: the list of choices, changing an expense, the follow-up to a promise, the reply without an id, and leaving out the permission wait. Tests cover all but changing an expense by name.
- The full test suite was not run, by project-owner decision for this work.

### 6. Known Limitations / Follow-ups
- The words come from the model, so it can still pass the wrong ones. The permission question names the entry; "Auto" mode does not ask.
- The check for promises knows English wording only.
- Written-out dates such as "December 27" are not matched; the app then asks instead of guessing.
- Budgets, categories, notes, and planner items are still found by the model.

## [1.3.0-dev.55] - Files Button on the Native Path

### 1. Date
2026-12-29

### 2. What Changed
- The robot button is now a files button. Tapping it lets the next message use workspace files, and it turns off once that message is sent. In `DIRECT_CHAT` builds these messages use native tool calls, without the plan review card.
- Choosing "Don't allow" shows "Skipped" and "Okay, I won't do that." instead of a failure, and no longer adds an entry to "Needs attention".
- In `DIRECT_CHAT` builds, an answer that claims a change ("I have deleted ...") is not shown when no change was made. The model gets one chance to do it; otherwise the app says nothing was changed.
- "I spent 50 on lunch" is now understood as adding an expense.
- `list_transactions` includes the end date and accepts a start or end date alone. The model is offered a date range only when it opens finances to read, because it limited searches to "this week" unasked.
- When the model asks for an id instead of looking for the item to change or delete, the app runs the lookups for it.

### 3. Why It Changed
- The robot button did nothing: its dialog could not open, because the assistant sits above the app's Navigator.
- On a device the model reported a deletion it had not made.

### 4. Files Affected
- Removed: `agent_task_start_dialog.dart`.
- Modified: `assistant_composer.dart`, `assistant_overlay.dart`, `chat_controller.dart`, `direct_chat_session.dart`, `activity_disclosure.dart`, `conversation_message_view.dart`, `agent_runner.dart`, `action_session.dart`, `list_transactions_tool.dart`, `finance_tool_support.dart`, `AI_RUNTIME_DESIGN.md`, `C4_UNIFIED_ASSISTANT.md`, and related tests.

### 5. Testing
- `flutter analyze`: no issues.
- Chat, composer, permission prompt, screen refresh, agent widgets, history, and application knowledge tests: 214 passed.
- `test/core/ai/agent`: 562 passed, 29 failed. The same 29 failed before this change.
- On a Realme RMX3085 with a `DIRECT_CHAT` debug build: an expense "yesterday" was saved with the right date; the files button switched on; "Don't allow" showed "Skipped"; an allowed deletion ran; a note was added and its deletion asked for by name.
- Not checked on the device: a request that really uses workspace files.
- The full test suite was not run, by project-owner decision for this work.

### 6. Known Limitations / Follow-ups
- The check for claimed changes knows English wording only, and does not cover a reply given without any tool call.
- Deleting an expense by its name is unreliable: on the device the model picked another expense, or asked for an id although it had the list. Notes worked. The permission question names the item; in "Auto" mode there is no question.
- A message with file access takes longer to start, because the model reads its instruction again.
- 26 tests in `test/features/shell` time out on `main` as well and were not changed.

## [1.3.0-dev.54] - Inline Progress That Stays in the Chat

### 1. Date
2026-12-28

### 2. What Changed
- Replaced the "Agent activity" card with one line without a frame, such as "Working…" or "Done · 2 steps". Tapping it shows the steps. It sits between the assistant's first sentence and the outcome.
- The steps stay in the conversation, also after the app restarts. They are read from the task records the app already kept, so older chats show them too; no data migration is needed.
- "Thinking…", "Working…", and the model start screens now show a light sweeping across the text instead of a spinner. It is still text when the device asks for reduced motion. "Generating…" is gone.
- In `DIRECT_CHAT` builds the model writes the first sentence itself, as a required part of its first tool call. The app's sentence is only a fallback, also when the model repeats the question.
- Lookups are answered with what was found, such as the note's title, instead of "Here are your notes".
- Fixed the message after a stopped one sometimes failing: a leftover native error from the stopped turn reached the next one.
- Fixed `list_upcoming` leaving out the last day when the end date has no time, and rejecting a range of one day.

### 3. Why It Changed
- The steps disappeared when a chat was reopened, and the card took attention away from the conversation.

### 4. Files Affected
- Added: `activity_disclosure.dart`, `conversation_message_view.dart`, `message_activity_provider.dart`, `task_activity.dart`, `cancellation_report_section.dart`, `glint_text.dart`, `conversation_message_view_test.dart`.
- Removed: `chat_activity_card.dart`.
- Modified: `chat_message_bubble.dart`, `assistant_overlay.dart`, `chat_controller.dart`, `model_installation_gate.dart`, `action_gateway.dart`, `action_session.dart`, `agent_runner.dart`, `agent_task_dao.dart`, `litert_engine.dart`, `InferenceChannelHandler.kt`, `list_upcoming_tool.dart`, `scheduling_tool_support.dart`, tool descriptions, `AI_RUNTIME_DESIGN.md`, and related tests.

### 5. Testing
- `flutter analyze`: no issues.
- Chat, inference runtime, application knowledge, model installation, composer, permission prompt, screen refresh, and history tests: 262 passed.
- `test/core/ai/agent`: 558 passed, 29 failed. The same 29 failed before this change.
- On a Realme RMX3085 with a `DIRECT_CHAT` debug build: first sentence, "Working…", steps, and outcome for notes, schedule, and spending questions; steps still shown after an app restart; a general question answered right after a stopped one.
- The full test suite was not run, by project-owner decision for this work.

### 6. Known Limitations / Follow-ups
- In older chats the steps appear above the whole reply, because the first sentence was not saved separately then.
- The model start screens were checked in widget tests only, not seen on the device.

## [1.3.0-dev.53] - Assistant Changes Appear on Open Screens

### 1. Date
2026-12-28

### 2. What Changed
- Library, Finances, Planner, and Memory now update by themselves when the assistant adds, edits, or deletes something.
- The assistant can leave out an expense or income date, and the app then uses today.
- The model is told which currency code everyday words like "pesos" mean, and that a short reply answers its own question.

### 3. Why It Changed
- Tabs stay open in the background and only reloaded after an edit made on that same screen, so items the assistant saved stayed invisible.
- The date was required, so the model guessed one. An expense added on an RMX3085 in December 2026 was dated May 2024 and did not show in the current month.

### 4. Files Affected
- Added: `assistant_changes_refresh_test.dart`.
- Modified: `database_providers.dart`, the library, finance, planner, and memory providers, `create_transaction_tool.dart`, `action_values.dart`, `direct_chat_session.dart`, finance tool descriptions, and related tests.

### 5. Testing
- New screen update tests → **4 / 4 passed**; they failed or could not run before the fix.
- Library, Finances, Planner, and Memory page tests → **126 / 126 passed**. `flutter analyze` → **No issues found!**
- `test/core/ai/agent` → **556 passed, 29 failed**; the same 29 failed before 1.3.0-dev.51. Chat, Finances, application knowledge, and screen update tests → **166 / 166 passed**.
- RMX3085: "Add an expense of 5 pesos" was saved with today's date and appeared on the open Finances screen. Tool descriptions were shortened slightly after that check.
- The full test suite was not run, by project-owner decision for this work.

### 6. Known Limitations / Follow-ups
- Entries already saved with a wrong date are not corrected.
- Answering the assistant's question with one short word was changed after it failed on the device, and has not been checked there again.

## [1.3.0-dev.52] - Assistant Uses App Tools Directly

### 1. Date
2026-12-28

### 2. What Changed
- In `DIRECT_CHAT` builds (still off by default), the model now calls the app's tools natively instead of writing JSON steps. There is no understanding card, and a task is created only when something runs.
- The reply starts with a short sentence such as "Got it! I'll check your schedule.", and the outcome follows in the same message.
- Six common read-only lookups are ready from the start. For anything else, `inspectDomain` opens the tools for one action in one domain.
- Permissions, audit, and Stop use the same code as before. Declining a permission ends the request. If the last step failed, the model's own text is not shown.
- The same successful call is not run twice in a request. Lookups may run again after a change.
- Chat history may now use half of what the instruction and tools leave free, instead of a limit that also counted them.

### 3. Why It Changed
- A read-only request took 41–48 seconds on an RMX3085 just to reach its approval card.

### 4. Files Affected
- Added: `action_session.dart`, `action_introduction.dart`, `native_agent_loop_test.dart`.
- Modified: `agent_runner.dart`, `agent_coordinator.dart`, `action_directory.dart`, `action_gateway.dart`, `direct_chat_session.dart`, `chat_controller.dart`, `assistant_overlay.dart`, `AI_RUNTIME_DESIGN.md`, and their tests.

### 5. Testing
- Chat, runtime, and application knowledge tests → **212 / 212 passed**. `flutter analyze` → **No issues found!**
- `test/core/ai/agent` → **554 passed, 29 failed**. The same 29 failed before 1.3.0-dev.51.
- RMX3085, debug build: schedule question answered in about 13 seconds, general questions in 4–6 seconds. On the build before the last instruction change: creating a note took 29 seconds, and deleting it reached its permission prompt in about 30 seconds; declining and allowing both worked.
- The full test suite was not run, by project-owner decision for this work.

### 6. Known Limitations / Follow-ups
- Adding, changing, and deleting are slower than lookups, because the model must read the opened tools first.
- A declined request is shown as "Failed" and listed under "Needs attention".
- The composer's agent mode still uses JSON steps and the understanding card.
- Internet requests, edits, and requests spanning two domains were not tested on a device.

## [1.3.0-dev.51] - Permissions Only for Deletes, Files & Internet

### 1. Date
2026-12-28

### 2. What Changed
- "Ask before sensitive operations" no longer asks before adding or editing events, to-dos, reminders, notes, transactions, budgets, categories, or memories. It still asks before deleting anything, changing workspace files, and going online.
- Added the `change` tool risk level for that work. `destructive` now means deleting, or changing files outside LatentSpace.
- "Allow for this request" now covers internet access only, for both searching and opening pages. Deletes and file changes are asked each time.
- Permission prompts are in plain words. Delete prompts name the item; internet prompts show the search or address. Tool names and risk labels are no longer shown.

### 3. Why It Changed
- Asking before every small change inside the app was slow and showed internal tool names. Deletes still ask because the assistant has no undo yet.

### 4. Files Affected
- Added: `permission_prompt_text.dart`.
- Modified: `agent_status.dart`, `tool_permissions.dart`, `agent_runner.dart`, `agent_tool.dart`, the notes, planner, finance and memory write tools, `permission_prompt_card.dart`, `application_knowledge_catalog.dart`, architecture docs, and their tests.

### 5. Testing
- See the test results recorded for 1.3.0-dev.52, which was verified together with this change.

### 6. Known Limitations / Follow-ups
- Most edits overwrite the old value and cannot be undone from the assistant.
- Older task history keeps the risk label recorded at the time.

## [1.3.0-dev.50] - Two Permission Options & Immediate Stop

### 1. Date
2026-12-28

### 2. What Changed
- Removed the "Ask every time" permission option. "Ask before sensitive operations" (default) and "Auto" remain. A stored "Ask every time" now reads as the default; no data migration is needed.
- Stopping a task or a chat answer now ends it at once instead of waiting for the model engine. The engine finishes in the background, and the next message waits for it.
- Repaired the model setup in two permission audit test files, which had failed before checking any permission since the model-loading change.

### 3. Why It Changed
- Asking before every harmless action cost users time.
- LiteRT-LM cannot be interrupted while it reads a prompt. One stop on an RMX3085 took 27 seconds to show, so Stop looked broken.

### 4. Files Affected
- Modified: `inference_coordinator.dart`, `agent_runner.dart`, `agent_status.dart`, `permission_preset.dart`, `permission_prompt_card.dart`, architecture docs, and their tests.

### 5. Testing
- Focused chat, runtime, settings, permission, and agent runner tests → **303 / 303 passed**. `flutter analyze` → **No issues found!**
- Permission audit test files → **25 tests still fail**. They failed before this change too, and expect a task whose only tool call was denied or failed to end as completed; the app now reports it as failed.
- The full test suite was not run, by project-owner decision for this work.

### 6. Known Limitations / Follow-ups
- The first message sent right after stopping can still wait while the engine finishes.
- The 25 outdated audit expectations need a separate update.

## [1.3.0-dev.49] - Action Directory & Gateway

### 1. Date
2026-12-28

### 2. What Changed
- Added `ActionDirectory`, which groups the available agent tools into domains from the existing application catalog. Direct chat now takes its domain list from it.
- Added `ActionGateway`, which opens one domain at a time, declares that domain's real tools to the model, and checks each requested call. It never runs a tool. The agent does not use it yet.
- Added translation between tool values and model values: decimal amounts instead of minor units, and local times instead of UTC.
- Fixed planner tools accepting dates that do not exist. February 30 was saved as March 2; it is now rejected.

### 3. Why It Changed
- In device tests the model filled in real tool parameters far more reliably than a generic action call, and misread minor units and dates.

### 4. Files Affected
- Added: `action_directory.dart`, `action_gateway.dart`, `action_values.dart`, `action_gateway_test.dart`.
- Modified: `direct_chat_session.dart`, `scheduling_tool_support.dart`, `AI_RUNTIME_DESIGN.md`, and their tests.

### 5. Testing
- Focused gateway tests → **12 / 12 passed**. Agent tool and application catalog tests → **399 / 399 passed**. Chat and runtime tests → **198 / 198 passed**.
- `flutter analyze` → **No issues found!**
- The full test suite was not run, by project-owner decision for this work.

### 6. Known Limitations / Follow-ups
- The gateway has not been run with the model on a device; that follows once the agent uses it.

## [1.3.0-dev.48] - Direct Chat Without The Intent Router (Off By Default)

### 1. Date
2026-12-28

### 2. What Changed
- Added direct chat behind `--dart-define=DIRECT_CHAT=true`. The model receives the message directly and either answers, with text streaming at once, or calls `inspectDomain`, which hands the message to the existing Agent Task flow. Understanding, permission, and audit behavior is unchanged.
- The model now sees every available tool name, grouped by domain. The intent router's capped list hides nine of them.
- Added `prepareTurn`, which reads the fixed instruction and chat history ahead of the next message, and reuse of an open native conversation when its content matches exactly.
- Without the flag, Chat still uses the intent router.
- Fixed the assistant's Stop button: with or without the flag, the first tap during an Agent Task started from a message did not cancel the task.

### 3. Why It Changed
- On an RMX3085, one general question took about 68 seconds, of which about 59 were spent in the intent router.

### 4. Files Affected
- Added: `direct_chat_session.dart`, `direct_chat_test.dart`, `assistant_composer_test.dart`.
- Modified: `assistant_composer.dart`, `chat_controller.dart`, `chat_state.dart`, `app_shell.dart`, `conversation_manager.dart`, `inference_turn.dart`, `inference_turn_budget.dart`, `inference_coordinator.dart`, `litert_engine.dart`, `litert_turn_codec.dart`, `InferenceChannelHandler.kt`, `StructuredTurnMapper.kt`, `AI_RUNTIME_DESIGN.md`, and runtime tests.

### 5. Testing
- On an RMX3085 with the flag on: the same general question finished in about 8 seconds, a follow-up in about 7 seconds with first words within 4 seconds, and a schedule request reached the Agent Task flow in 4 seconds. Preparation took 12 seconds after the model loaded.
- Focused Chat tests → **121 / 121 passed**. Focused assistant composer tests → **2 / 2 passed**. Focused runtime tests → **77 / 77 passed**.
- `flutter analyze` → **No issues found!**
- `flutter build apk --debug --target-platform android-arm64 --dart-define=DIRECT_CHAT=true` → **succeeded**.
- Not passing, with the same failures before this change: 26 shell widget tests (notification plugin not initialized in the test environment) and 5 tests in `agent_coordinator_cleanup_test.dart`.
- The full test suite was not run, by project-owner decision for this work.

### 6. Known Limitations / Follow-ups
- The Stop button fix and preparation after an Agent Task have not been checked on a device.
- A message sent during preparation waits for it to finish.
- Requests that use app data still run the existing Agent Task flow at its current speed. The schedule request took a further 48 seconds to show its Understanding card.

## [1.3.0-dev.47] - Structured Inference Turns & LiteRT-LM 0.21.0

### 1. Date
2026-12-28

### 2. What Changed
- Upgraded LiteRT-LM Android from `0.19.1` to `0.21.0`. This also affects current Chat and Agent generation.
- Added structured inference turns with native tool calling through `InferenceCoordinator.generateTurn`: system instruction, message history, and tool declarations in; text deltas and tool calls out. No application feature uses it yet.
- Added an input budget for whole structured turns, with deterministic trimming of old history and older tool results.
- `LiteRtEngine` now listens for native events before starting generation, so early tokens cannot be lost. Native stream errors now surface as `InferenceEngineException`.

### 3. Why It Changed
- Prepares the runtime for model-driven tool calling. On a device, LiteRT-LM `0.19.1` emptied free-form object arguments under constrained decoding, and the installed model asks for `0.20.0` or newer.

### 4. Files Affected
- Added: `inference_turn.dart`, `inference_turn_budget.dart`, `litert_turn_codec.dart`, `StructuredTurnMapper.kt`, and focused runtime tests.
- Modified: `inference_coordinator.dart`, `litert_engine.dart`, `InferenceChannelHandler.kt`, `android/app/build.gradle.kts`, `docs/architecture/AI_RUNTIME_DESIGN.md`.

### 5. Testing
- Focused runtime, AgentRunner, service-provider, and ChatController tests → **184 / 184 passed** (169 before the change).
- `flutter analyze` → **No issues found!**
- `flutter build apk --debug --target-platform android-arm64` → **succeeded**.
- The full test suite was not run, by project-owner decision for this work.

### 6. Known Limitations / Follow-ups
- On an RMX3085, the updated application loaded the model and answered one Chat message. Agent tasks were not tried on a device.
- Structured turns have run on a device only in a separate test harness, not through the application's own native path.

## [1.3.0-dev.46] - Model Installation & Lifecycle

### 1. Date
2026-12-27

### 2. What Changed
- Added automatic first-launch installation of the single required Gemma 4 E2B IT LiteRT-LM artifact using a revision-pinned Android WorkManager download to app-private internal storage.
- Added exact-size and SHA-256 verification, temporary-file promotion, restart recovery, progress observation, storage checks, and retryable lifecycle states. Model loading remains owned by `InferenceCoordinator`, and Chat/Agent inference is gated on readiness.
- Added an Android download notification with live downloaded size and progress while LatentSpace is backgrounded; it is removed while the app is visible. The native enqueue and worker paths now short-circuit if the final model already exists, including a startup race.
- Added a full-screen first-install experience and removed the obsolete SAF model importer and its native channel while preserving the shared inference engine and native inference channel.
- Combined ordinary Chat intent classification and answer generation into one local-model response, avoiding the former second inference for normal conversational turns while preserving Agent routing and safe fallback behavior.
- Documented official artifact provenance, license, background scheduling limits, and lifecycle behavior.

### 3. Why It Changed
- Removes manual model management while ensuring an incomplete, corrupt, or unverified artifact cannot be treated as ready for local inference.

### 4. Files Affected
- Added: `lib/core/ai/runtime/model_lifecycle/`, `lib/features/model_installation/`, `android/app/src/main/kotlin/com/latentspace/app/ModelDownloadChannelHandler.kt`, `android/app/src/main/kotlin/com/latentspace/app/ModelDownloadNotification.kt`, `android/app/src/main/kotlin/com/latentspace/app/ModelDownloadWorker.kt`, focused lifecycle tests.
- Modified: startup and service providers, `InferenceCoordinator` readiness guard, Android manifest and Gradle configuration, README and architecture/roadmap documentation.
- Removed: `ModelFileManager`, `ModelDescriptor`, `ModelImportChannelHandler`, and importer-only engine test coverage.

### 5. Testing
- Focused lifecycle, integrity, inference-coordinator, LiteRT engine, and installation-screen tests → **37 / 37 passed**.
- Follow-up lifecycle and installation UI tests, including the installed-model startup race → **23 / 23 passed**.
- Focused Chat feature tests → **108 / 108 passed**; focused AgentRunner tests → **68 / 68 passed**.
- `flutter analyze` → **No issues found!**
- Android `:app:compileDebugKotlin --no-daemon` → **BUILD SUCCESSFUL**.
- `git diff --check` → clean.

### 6. Known Limitations / Follow-ups
- Android may defer or stop background work due to connectivity, storage, battery, force-stop, foreground-service, or scheduler constraints. WorkManager recovery and HTTP Range resumption are best effort and cannot promise uninterrupted downloading.
- Android notification permission is requested when model downloading begins. If declined, Android may limit the visible notification while the foreground worker continues; Android can still surface the active foreground service in its system task manager.
- Live Android device behavior was not verified. The official artifact is large (2,481,831,936 bytes) and requires internet plus temporary internal-storage headroom for initial installation. The repository has no native WorkManager worker test harness; native download recovery was compile-checked and its Dart lifecycle integration was unit-tested, but not exercised against Android services or a live network.


All notable changes to the LatentSpace project will be documented in this file.

## [1.3.0-dev.44] - Unified Natural-Language Request Routing

### 1. Date
2026-12-25

### 2. What Changed
- Completed Project-Owner-approved unified natural-language request routing, merged in PR #123 (merge commit `cdd1541`, implementation commit `6af5038`):
  - Added pure, deterministic `AssistantRequestRouter` (`lib/features/chat/services/assistant_request_router.dart`) to classify natural-language messages with zero extra model latency on normal chat. Ambiguous requests (such as `"Take care of my schedule."`) stay on the chat path to ask for clarification.
  - Updated `ChatController` (`lib/features/chat/controllers/chat_controller.dart`) so actionable/personal-data requests sent through the single Chat input route through the existing `AgentCoordinator` → `AgentRunner` → `ToolExecutor` → `ToolPermissionPolicy` pipeline with `enableFilesystem: false` (explicit *Start Agent Task* remains for toggling workspace filesystem access).
  - Threaded bounded prior conversation turns (`maxTurns = 6`, `maxCharsPerLine = 300`, completed turns only, whitespace-collapsed, labeled `"Recent conversation (reference context only):"`) through `AgentCoordinator`, `AgentRunner`, and `AgentPromptBuilder` so follow-up action requests retain context.
  - Updated `ChatPromptBuilder` and `docs/architecture/C4_UNIFIED_ASSISTANT.md` to document the unified routing flow, clarification behavior, permission guarantees, and context boundaries.
  - Added `test/features/chat/assistant_request_router_test.dart`, `test/features/chat/unified_routing_integration_test.dart`, and updated `test/features/chat/chat_controller_cleanup_test.dart`.

### 3. Why It Changed
- Normal messages sent through the Chat input previously ran only the tool-free `ChatPromptBuilder` path, forcing users to manually choose *Start Agent Task* for everyday actions. Unified routing lets users communicate naturally through one input while keeping all existing permission, understanding-approval, and cancellation safeguards intact.

### 4. Files Affected
- Added: `lib/features/chat/services/assistant_request_router.dart`, `test/features/chat/assistant_request_router_test.dart`, `test/features/chat/unified_routing_integration_test.dart`
- Modified: `lib/features/chat/controllers/chat_controller.dart`, `lib/features/chat/services/chat_prompt_builder.dart`, `lib/core/ai/agent/agent_coordinator.dart`, `lib/core/ai/agent/agent_runner.dart`, `lib/core/ai/agent/agent_prompt_builder.dart`, `test/features/chat/chat_controller_cleanup_test.dart`, `docs/architecture/C4_UNIFIED_ASSISTANT.md`

### 5. Testing
- Full `flutter analyze` → **No issues found! (exit 0)**.
- Full `flutter test --reporter=compact` → **2,215 / 2,215 passed** (+6 over the `2,209` baseline on `d0eb033`).
- `git diff --check` → clean.
- GitHub required check (`GitGuardian Security Checks`) → passed; independent Architecture, Security & Permissions, and QA reviews → APPROVE (0 blocking findings).

### 6. Known Limitations / Follow-ups
- Non-blocking reviewer follow-ups: add `meetings?` to the `my|our|...` alternation in `_personalDataPattern`, narrow conceptual filtering for phrases like `"explain research methodology"` or conceptual URL mentions, allow leading `"Can you ..."` in `_ambiguousRequestPattern`, and tighten `ChatPromptBuilder` wording to `"No tools run in this reply..."`.
- Live device/APK verification remains queued for **M7-T5 — Release Readiness**.
- M7-T7 Application Awareness & Inference Budgeting: application catalog, page context, library summary, inference budgeting with deterministic trimming and tool compaction, narrow navigation via `open_app_destination` tool, and shared microcopy for live/persisted progress are implemented and verified.

## [1.3.0-dev.45] - Application Awareness & Inference Budgeting (M7-T7)

### 1. Date
2026-12-27

### 2. What Changed
- Completed M7-T7 application awareness, inference budgeting, live/persisted progress, navigation, and shared microcopy, merged in PR #124 (implementation commit `65e0ba6`):
  - Added application capability and destination catalog (`lib/core/ai/application_knowledge/application_knowledge.dart`) with `AppDestination` enum and `AppCapability` model.
  - Added page awareness layer (`lib/core/ai/application_knowledge/page_context.dart`) tracking current screen context.
  - Added inference budgeting with deterministic trimming (`lib/core/ai/runtime/budget/inference_input_budget.dart`) prioritizing history before safety and protected section fallbacks.
  - Added tool spec compaction via `AgentToolPromptFormatter` shorthand types and clipped descriptions.
  - Added observation compaction via `AgentPromptBuilder` deterministic trimming of historical successful observations.
  - Added narrow navigation gateway (`lib/core/ai/navigation/app_navigation_gateway.dart`) enabling `open_app_destination` tool for `AppDestination` enums.
  - Added shared microcopy for live and persisted progress updates across agent tasks.

### 3. Why It Changed
- Ensures the assistant remains aware of the app's state and capabilities while keeping input prompts within the 4096-token limit through deterministic compaction and budgeting. All 2,215+ tests pass, including new suites for budgeting and compaction.

### 4. Files Affected
- Added: `lib/core/ai/application_knowledge/application_knowledge.dart`, `lib/core/ai/application_knowledge/page_context.dart`, `lib/core/ai/runtime/budget/inference_input_budget.dart`, `lib/core/ai/agent/agent_tool_prompt_formatter.dart`, `lib/core/ai/agent/agent_prompt_builder.dart`, `lib/core/ai/navigation/app_navigation_gateway.dart`
- Modified: `docs/architecture/C4_UNIFIED_ASSISTANT.md`, `docs/architecture/AI_RUNTIME_DESIGN.md`, `docs/architecture/APPLICATION_ARCHITECTURE.md`, `docs/roadmap/PROJECT_MILESTONES.md`, `CHANGELOG.md`

### 5. Testing
- Full `flutter analyze` → **No issues found! (exit 0)**.
- Full `flutter test --reporter=compact` → **2,215 / 2,215 passed** (all Task 1-7 suites including new budgeting and compaction regression tests).
- `git diff --check` → clean.
- GitHub required check → passed; independent Architecture, Security & Permissions, and QA reviews → APPROVE (0 blocking findings).

### 6. Known Limitations / Follow-ups
- Non-blocking reviewer follow-ups: tighter namespace collision avoidance in tool compaction, optional global-only memory filtering in budget trimming, and edge-case validation of protected section fallbacks when history is exactly at the token boundary.

## [1.3.0-dev.43] - Recovery & Data Reliability (M7-T4)

### 1. Date
2026-12-25

### 2. What Changed
- Completed M7-T4 recovery and data reliability hardening, merged in PR #121 (merge commit `2df2f0f`, implementation commit `f7b8332`):
  - Added `TaskRecoveryAssessment.hasUncertainActions` (`pendingCount > 0 && taskStatus == AgentTaskStatus.interrupted`) in `lib/core/reversal/recovery_assessment.dart` and updated `RecoveryCard` (`lib/features/history/widgets/recovery_card.dart`) to warn clearly that interrupted pending actions have an uncertain outcome and must not be repeated blindly. Pending entries are never automatically retried, reversed, or deleted.
  - Added per-task failure isolation in `RecoveryService.recoverInterruptedTasks` (`lib/core/services/recovery_service.dart`), recording `failedTaskIds` on `RecoveryResult` (backward-compatible default `const []`) so one damaged task record never blocks recovery of other valid orphaned tasks.
  - Added `DatabaseBackupService` (`lib/core/database/database_backup_service.dart`): `createBackup` (`VACUUM INTO` with SQLite single-quote escaping to a staged file in `destination.parent`, integrity check, overwrite protection), `verifyBackup` (read-only `PRAGMA integrity_check == 'ok'`, rejecting missing/empty/corrupted files), and `restoreBackup` (enforces `required bool databaseClosed`, verifies both source backup and staged copy, moves `-wal`/`-shm` sidecars to temp backup paths, deletes old sidecars only after rename succeeds, rolls back original + sidecars on any failure, and returns typed content-free `DatabaseBackupException` values). Documents the required close-before-restore caller workflow.
  - Added 6 focused tests across `test/core/services/crash_recovery_integration_test.dart` (3× restart idempotency, `hasUncertainActions`, `RecoveryCard` warning, per-task failure isolation), `test/core/database/database_backup_service_test.dart` (round-trip fidelity for Notes/Todos/Memory, `databaseClosed: false` rejection, stale WAL/SHM cleanup, overwrite protection, preservation on bad backups), and `test/core/database/migration_v1_to_v9_test.dart` (genuine SQLite v1 → v9 upgrade, `user_version == 9`, `PRAGMA integrity_check == 'ok'`, v1 data survival, v5–v9 durability across close/reopen).

### 3. Why It Changed
- Ensures LatentSpace handles crashes without repeating uncertain actions or letting one damaged task block recovery, and provides a safe, verified local SQLite backup/restore foundation.

### 4. Files Affected
- Added: `lib/core/database/database_backup_service.dart`, `test/core/services/crash_recovery_integration_test.dart`, `test/core/database/database_backup_service_test.dart`, `test/core/database/migration_v1_to_v9_test.dart`
- Modified: `lib/core/reversal/recovery_assessment.dart`, `lib/core/services/recovery_service.dart`, `lib/features/history/widgets/recovery_card.dart`

### 5. Testing
- Full `flutter analyze` → **No issues found! (exit 0)**.
- Full `flutter test --reporter=compact` → **2,209 / 2,209 passed** (+6 over the `2,203` baseline on `91cfe2b`).
- `git diff --check` → clean.
- GitHub required check (`GitGuardian Security Checks`) → passed; independent Architecture, Security & Data-Safety, and QA reviews → APPROVE (0 blocking findings).

### 6. Known Limitations / Follow-ups
- Non-blocking reviewer follow-ups: stricter `rows.length == 1 && rows.first.values.first == 'ok'` check in `verifyBackup`, `-journal` sidecar handling for non-WAL DBs, guarding `_rollbackRestore` against masking the original exception, softening pre-existing `"The task can be retried."` copy in `RecoveryService` when uncertain actions may exist, and minor test tightening (`overwrite: true`, `addTearDown` for `db.close()`, epoch-millis v1 timestamps and sample event/tool-call rows).

## [1.3.0-dev.42] - Cross-Capability Integration & Permissions Audit (M7-T3)

### 1. Date
2026-12-25

### 2. What Changed
- Completed M7-T3 cross-capability integration and permissions audit, merged in PR #119 (merge commit `72de57b`, implementation commit `6ed8ae1`):
  - Added full production `toolRegistryProvider` audit (`test/core/ai/agent/full_registry_permission_audit_test.dart`, 4 tests): verifies unique non-empty metadata, valid `ToolRisk`, `type: 'object'` parameter schemas, risk vs `ToolReversibility` (`noSideEffects` → `safe`/`external`; mutating tools never `safe`; `web_search`/`read_webpage` → `external`), all three `PermissionPromptMode` policies (`askEveryTime`, `askDestructive`, `neverAsk`), denied-operation blocking, missing approval handler fail-safe (`ApprovalState.denied`, zero writes), and single audited execution of approved destructive actions.
  - Added focused cross-capability integration tests (`test/core/ai/agent/cross_capability_integration_test.dart`, 4 tests): verifies Memory + Notes + Scheduling flow, `ws-a` vs `ws-b` workspace and sensitivity isolation with zero value leakage, post-action error observation preserving prior persisted Todo exactly once, denied write executing zero side effects, and mid-task model failure ending in `AgentTaskStatus.failed` (never `completed`).
  - Zero production defects or permission-bypass paths were found; zero production code files were modified.

### 3. Why It Changed
- Verifies that every real registered tool (not only test doubles) honors risk, reversibility, permission modes, workspace/sensitivity isolation, error preservation, and honest task completion.

### 4. Files Affected
- Added: `test/core/ai/agent/full_registry_permission_audit_test.dart`, `test/core/ai/agent/cross_capability_integration_test.dart`

### 5. Testing
- Full `flutter analyze` → **No issues found! (exit 0)**.
- New M7-T3 suites → **8 / 8 passed** (4 in `full_registry_permission_audit_test.dart`, 4 in `cross_capability_integration_test.dart`).
- Full `flutter test --reporter=compact` → **2,203 / 2,203 passed** (+8 over the `2,195` baseline on `5012aed`).
- `git diff --check` → clean.
- GitHub required check (`GitGuardian Security Checks`) → passed; independent Architecture, Security, and QA reviews → APPROVE (0 blocking findings).

### 6. Known Limitations / Follow-ups
- Non-blocking reviewer follow-ups: drive `AgentRunner` directly for each persisted `PermissionPromptMode` (and assert against `PermissionPromptMode.all`), split the denied-write and model-failure test into two separate tests using an explicit inference exception, and extend non-leakage assertions in the isolation test to `call.errorDetails` and `engine.prompts.last`.

## [1.3.0-dev.41] - Reliability Hardening (M7-T2)

### 1. Date
2026-12-24

### 2. What Changed
- Completed M7-T2 reliability hardening, merged in PR #117 (merge commit `a377cde`, implementation commit `93557fd`):
  - Added local-model `InferenceFailureKind` classification (`modelUnavailable`, `modelBusyOrSwitching`, `timeout`, `contextLimit`, `invalidOutput`, `interruptedStream`, `unknown`), `InferenceFailureException`, `classifyInferenceFailure`, and actionable content-free `inferenceFailureMessage` (`lib/core/ai/runtime/inference_failure.dart`). Local-models-only scope.
  - Added optional `generationTimeout` (`null` default) on `AgentRunner`; when triggered, invokes `inferenceCoordinator.cancel(operation)` scoped strictly to that task's `operation.id`, cancels the timer in `finally`, fails honestly with timeout status (never `completed`), and preserves earlier recorded tool observations.
  - Added post-`await` `_disposed || _cancelChatRequested` guards in `ChatController.sendMessage` after both `getContextMessages` and `_retrieveMemoriesSafely` so cancelling mid-lookup never starts orphaned inference. `_retrieveMemoriesSafely` logs transient failures in `kDebugMode` and degrades cleanly to empty memories while rethrowing SQLite integrity/corruption codes (`11`, `19`, `26`).
  - Fixed the lone remaining `prefer_initializing_formals` info in `lib/core/conversations/conversation_manager.dart:287` (`StreamingMessageBuffer`), bringing `flutter analyze` to **0 issues (exit 0)**.
  - Added minor hygiene fixes: collapsed whitespace on `source` in `MemoryRetriever._formatLine`, added a blank line after `MemoryRetriever.formatForPrompt` in `AgentPromptBuilder`, restored the doc comment above `_PermissionRequestFailure`, and removed redundant parentheses around `isTokenCancelled` in `AgentRunner`.
- Added 11 tests across `test/core/ai/runtime/inference_failure_test.dart`, `test/features/chat/chat_controller_reliability_test.dart`, and `test/core/ai/agent/agent_runner_test.dart` (and updated `handles model errors safely` to assert the safe `modelUnavailable` message).

### 3. Why It Changed
- Ensures local model failures, timeouts, interrupted streams, and mid-retrieval cancellations fail honestly without losing task observations, starting orphaned inference, hiding database corruption, or exposing raw internal errors.

### 4. Files Affected
- Added: `lib/core/ai/runtime/inference_failure.dart`, `test/core/ai/runtime/inference_failure_test.dart`, `test/features/chat/chat_controller_reliability_test.dart`
- Modified: `lib/core/ai/agent/agent_runner.dart`, `lib/core/ai/agent/agent_prompt_builder.dart`, `lib/core/conversations/conversation_manager.dart`, `lib/core/memory/memory_retriever.dart`, `lib/features/chat/controllers/chat_controller.dart`, `test/core/ai/agent/agent_runner_test.dart`

### 5. Testing
- Full `flutter analyze` → **No issues found! (exit 0)**.
- Full `flutter test --reporter=compact` → **2,195 / 2,195 passed** (+11 over the `2,184` baseline on `828b507`).
- `git diff --check` → clean.
- GitHub required check (`GitGuardian Security Checks`) → passed; independent Architecture, Security, and QA reviews → APPROVE (0 blocking findings).

## [1.3.0-dev.40] - ConversationSubscriptionManager Extraction

### 1. Date
2026-12-24

### 2. What Changed
- Extracted Drift conversation and message stream subscription lifecycle from `ChatController` into `ConversationSubscriptionManager` (`lib/features/chat/services/conversation_subscription_manager.dart`), merged in PR #116 (merge commit `828b507`, implementation commit `7484356`).
- Scoped strictly to `watchById` and `watchMessages` subscriptions; inference generation, `_chatOperation`, `_cancelChatRequested`, agent subscriptions, stale-event guards, and M6-T5 `memoryRetrieverProvider` remain in `ChatController`.
- Added 4 unit tests in `test/features/chat/conversation_subscription_manager_test.dart` covering captured IDs, resubscribe cancellation, `dispose()` ignoring later subscribes, and `onMessagesError` forwarding plus post-dispose suppression.

### 3. Why It Changed
- Separates Drift stream subscription management from inference generation and agent orchestration state in `ChatController`, improving readability and unit-testability.

### 4. Files Affected
- Added: `lib/features/chat/services/conversation_subscription_manager.dart`, `test/features/chat/conversation_subscription_manager_test.dart`
- Modified: `lib/features/chat/controllers/chat_controller.dart`

### 5. Testing
- Targeted `flutter analyze` (3 files) → 0 issues; full `flutter analyze` → only the then-pre-existing info at `conversation_manager.dart:287`.
- Focused `test/features/chat/` → 39 / 39 passed; full `flutter test` → 2,184 / 2,184 passed (+4 over `2,180`).
- Independent Architecture and QA reviews → APPROVE (after QA test fix for post-dispose error suppression).

## [1.3.0-dev.39] - CancellationManager Extraction

### 1. Date
2026-12-24

### 2. What Changed
- Extracted per-task cancellation state, cooperative `ToolCancellation` token lifecycle, and `Future.any` race handling from `AgentRunner` into `CancellationManager` (`lib/core/ai/agent/cancellation_manager.dart`), merged in PR #115 (merge commit `c4f3ca9`, implementation commit `eef0c35`).
- Preserved all cancellation guarantees (`begin()` disposes prior token, idempotent `cancel()`, immediate pre-cancelled race resolution, losing-future error observation, stack-trace preservation, and `isTokenCancelled` spurious-cancellation protection) and M6-T5 `memoryRetriever` wiring.
- Added 8 unit tests in `test/core/ai/agent/cancellation_manager_test.dart`.

### 3. Why It Changed
- Separates cancellation lifecycle and race-safety logic from task orchestration in `AgentRunner`, reducing complexity and making cancellation behavior independently unit-testable.

### 4. Files Affected
- Added: `lib/core/ai/agent/cancellation_manager.dart`, `test/core/ai/agent/cancellation_manager_test.dart`
- Modified: `lib/core/ai/agent/agent_runner.dart`

### 5. Testing
- Targeted `flutter analyze` (3 files) → 0 issues; full `flutter analyze` → only the then-pre-existing info at `conversation_manager.dart:287`.
- Focused agent tests → 70 / 70 passed; full `flutter test` → 2,180 / 2,180 passed (+8 over `2,172`).
- Independent Architecture, Security & Race-Safety, and QA reviews → APPROVE.

## [1.3.0-dev.38] - Intelligent Memory Retrieval (M6 Complete)

### 1. Date
2026-12-24

### 2. What Changed
- Added M6-T5 bounded, relevance-ranked shared-memory retrieval, merged in PR #113 (merge commit `9d3a6a9`, implementation commit `41370d3`):
  - Added explicit `globalOnly` filtering across `MemoryItemDao.getItems`, `MemoryQuery`, and `MemoryService.query` (`t.workspaceId.isNull()` in SQL). Rejects combining `globalOnly: true` with a non-null `workspaceId` (`ArgumentError` in DAO, `MemoryException(MemoryErrorCode.invalidWorkspace)` in service).
  - Added `MemoryRetriever` (`lib/core/memory/memory_retriever.dart`): zero DB queries on blank/stop-word-only queries, normalized `workspaceId` isolation (`globalOnly: true` when `null`, exact workspace match when non-null matching M6-T3 `isAgentAccessible`), boundary re-checks for `deletedAt`/`state`/`sensitivity`/`workspaceId`, keyword ranking (key `+3`, tags `+2`, value `+1` with origin/confidence/recency tie-breaks), exact `maxChars` budgeting covering header + newlines + lines + closing delimiter, and `sourceLabel ?? sourceType` fallback.
  - Integrated single-pass retrieval into Agent (`AgentRunner`, `AgentPromptBuilder`, `service_providers.dart` `memoryRetrieverProvider`) and Chat (`ChatController`, `ChatPromptBuilder`). Memories are framed as untrusted reference data with an explicit closing delimiter (`End of saved memories.`), omitted entirely when empty, and paired with duplicate-avoidance guidance in Agent prompts.
- Added 9 tests in `test/core/memory/memory_retriever_test.dart` and `test/core/ai/agent/agent_runner_test.dart` covering zero-query short-circuiting, gating, >100-row `globalOnly` isolation, conflict rejection, exact framing budget, prompt omission, and single retrieval per task.
- All five M6 Shared Memory tasks (M6-T1 through M6-T5) are now merged and verified on `main`; M6 is marked **Complete**.

### 3. Why It Changed
- M6-T5 lets Chat and Agent tasks selectively recall relevant, safe, workspace-isolated memories without dumping every saved memory into local-model context or starving global memories behind workspace-scoped rows.

### 4. Files Affected
- Added: `lib/core/memory/memory_retriever.dart`, `test/core/memory/memory_retriever_test.dart`
- Modified: `lib/core/database/daos/memory_item_dao.dart`, `lib/core/memory/memory_models.dart`, `lib/core/memory/memory_service_query.dart`, `lib/core/ai/agent/agent_prompt_builder.dart`, `lib/core/ai/agent/agent_runner.dart`, `lib/features/chat/services/chat_prompt_builder.dart`, `lib/features/chat/controllers/chat_controller.dart`, `lib/core/services/service_providers.dart`, `test/core/ai/agent/agent_runner_test.dart`

### 5. Testing
- Targeted `flutter analyze` (11 touched files) → 0 issues found.
- Full `flutter analyze` → only the pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`.
- Focused tests (`test/core/memory/`, `test/core/ai/agent/agent_runner_test.dart`, `test/features/chat/`) → 290 / 290 passed.
- Full `flutter test` suite → 2,172 / 2,172 passed (+9 over the 2,163 baseline on `388a6c1`).
- GitHub required check (`GitGuardian Security Checks`) → passed; independent Architecture, Security, and QA reviews → APPROVE (0 blocking findings).

### 6. Known Limitations / Follow-ups
- Non-blocking reviewer follow-ups: collapse whitespace on `sourceLabel` inside `MemoryRetriever._formatLine`, add a blank line after `MemoryRetriever.promptFooter` and extract the duplicated prompt helper in `AgentPromptBuilder`, check `_disposed || _cancelChatRequested` after `await memoryRetriever.retrieve(...)` in `ChatController.sendMessage`, and add tests for `suspended` state, `sourceLabel == null` fallback, and exact `maxChars == formatted.length` boundary.

## [1.3.0-dev.37] - Memory UI

### 1. Date
2026-12-24

### 2. What Changed
- Added the M6-T4 shared-memory UI (`lib/features/memory/`), merged in PR #111 (merge commit `fd4f537`, implementation commit `f511b44`): `MemoryPage` (search bar, horizontal category `FilterChip` bar, loading/empty/filtered-empty/safe-error states with retry), `MemoryTile` (value, category badge, sensitivity badge with lock icon for non-normal levels, up to 3 tags, source label with `sourceType` fallback, updated date), `MemoryEditSheet` (read-only metadata, value editor bounded by `MemoryPolicy.maxValueLength`, confirmed soft-delete dialog, early `_busy` double-tap guards, fixed content-free error messages), and `memory_providers.dart`.
- Wired a Shared Memory entry button (`Symbols.psychology_rounded`) in `LibraryPage` (`lib/features/library/pages/library_page.dart`) opening `MemoryPage`.
- Every read and write goes exclusively through `MemoryService` (`memoryServiceProvider`), enforcing `MemoryPolicy`; zero direct DAO/DB access from the UI.
- Removed the unused `sensitivity` parameter from `MemoryUiController.updateMemory`, fixed nullable `sourceLabel` rendering in `MemoryEditSheet`, and used `AppSpacing.xxs`/`AppSpacing.xs` in `MemoryTile`.
- Added 5 widget tests in `test/features/memory/memory_page_test.dart` covering empty state, display/search, edit/soft-delete, category chip filtering, and empty-value validation error.

### 3. Why It Changed
- M6-T4 (W4) gives users direct visibility and control over saved shared memories (view, search, filter, edit, confirmed soft-delete, and sensitivity/source/date inspection).

### 4. Files Affected
- Added: `lib/features/memory/providers/memory_providers.dart`, `lib/features/memory/widgets/memory_tile.dart`, `lib/features/memory/widgets/memory_edit_sheet.dart`, `lib/features/memory/pages/memory_page.dart`, `test/features/memory/memory_page_test.dart`
- Modified: `lib/features/library/pages/library_page.dart`

### 5. Testing
- Targeted `flutter analyze` (`lib/features/memory/`, `library_page.dart`, `test/features/memory/`) → 0 issues.
- Full `flutter analyze` → only the pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`.
- Focused `test/features/memory/memory_page_test.dart` → 5 / 5 passed.
- Full `flutter test` suite → 2,163 / 2,163 passed (+5 over the 2,158 baseline on `4475bd2`).
- GitHub required check (`GitGuardian Security Checks`) → passed; independent Security review → APPROVE; Architecture review required fix (`sourceLabel` fallback) applied and verified.

### 6. Known Limitations / Follow-ups
- `memoriesListProvider` queries up to `MemoryQuery.maxLimit` (200) items across workspaces and applies text search client-side over that page.
- Date formatting helper in `MemoryEditSheet` duplicates `MemoryTile`'s formatter (non-blocking nit).

## [1.3.0-dev.36] - Memory Agent Tools

### 1. Date
2026-12-24

### 2. What Changed
- Added the M6-T3 shared-memory agent tools (`lib/core/ai/agent/tools/memory/`), merged in PR #109 (merge commit `ccbe209`, implementation commit `c5b1bca`): safe reads (`list_memories`, `read_memory`, `noSideEffects`) and permissioned destructive writes (`save_memory`, `correct_memory`, `delete_memory`, honestly marked `irreversible`).
- Wired `createMemoryTools(memoryService)` into `toolRegistryProvider` (`lib/core/services/service_providers.dart`). Every tool receives `MemoryService` via constructor injection and never touches DAOs or the database directly.
- Enforced `active`, non-deleted, `normal`-sensitivity, and normalized `workspaceId` gating across all five tools via `MemoryToolSupport.isAgentAccessible`; `read_memory`, `correct_memory`, `delete_memory`, and inaccessible duplicate/conflict paths in `save_memory` return the identical fixed message (`Memory not found or not accessible`).
- Hardened `save_memory` from independent security review: pre-checks sensitivity via `MemoryPolicy` before calling `MemoryService.contribute` so non-`normal` new writes are rejected with zero DB writes, paginates `_hasAccessibleKeyConflict` past `MemoryQuery.maxLimit` (200), and marks agent writes `MemoryOrigin.agent`.
- Paginated `list_memories` past foreign-workspace rows in global scope (`workspaceId == null`) so global items are never starved.
- Added cooperative cancellation checks (`context.throwIfCancelled()`) before all writes and 11 new tests in `test/core/ai/agent/tools/memory/memory_tools_test.dart`; updated the expected tool list in `test/core/ai/agent/agent_runner_test.dart`.

### 3. Why It Changed
- M6-T3 (W3) lets the assistant read and, with user approval, save, correct, and soft-delete normal-sensitivity workspace-scoped memories through the shared domain service and permission system.

### 4. Files Affected
- Added: `lib/core/ai/agent/tools/memory/{correct_memory_tool,delete_memory_tool,list_memories_tool,memory_tool_support,memory_tools,read_memory_tool,save_memory_tool}.dart`, `test/core/ai/agent/tools/memory/memory_tools_test.dart`
- Modified: `lib/core/services/service_providers.dart`, `test/core/ai/agent/agent_runner_test.dart`

### 5. Testing
- `flutter analyze` → only the pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`.
- Focused suites (`memory_tools_test.dart`, `agent_runner_test.dart`, `service_providers_test.dart`, `tool_reversibility_test.dart`) → 91 / 91 passed.
- `flutter test` (full suite) → 2,158 / 2,158 passed (+11 new tests over the 2,147 baseline on `3131b9f`).
- GitHub required check (`GitGuardian Security Checks`) → passed; independent Architecture and Security reviews → APPROVE.

### 6. Known Limitations / Follow-ups
- Inherent write-conflict/duplicate error oracle in `save_memory` (`notAccessibleMessage` vs `'already exists'` vs `'created'`) without silent discard.
- Minor TOCTOU window between `getById` accessibility check and `MemoryService.correct`/`softDelete` (optional in-transaction preconditions can be tracked as a follow-up).

## [1.3.0-dev.35] - Memory Domain Service

### 1. Date
2026-12-24

### 2. What Changed
- Added the M6-T2 memory domain service: `MemoryPolicy` enforces write-time content rules (credential/secret rejection, HTML/control/binary rejection, length bounds, normalization, SHA-256 hashing, sensitivity classification that can only rise, and validation of sources, keys, tags, links, workspace ids and event reasons) and `MemoryService` is the only write path to the memory tables.
- `MemoryService` provides de-duplicated, transactional `contribute`, revisioned `correct` with prior/new audit events, soft delete/restore/purge, suspend/orphan/reattach and source removal/reattach handling, plus deterministic, clock-injected retention maintenance (90-day derived expiry, 30-day deleted purge, revision pruning, quota warnings) and `memoryServiceProvider`. Retention limits and the quota soft cap live in `app_settings`.
- Typed `MemoryException` errors with content-free messages, and promoted `crypto` to a direct dependency for SHA-256.
- Hardened policy and service behavior from independent security review: credential-policy bypasses, sensitivity raise on duplicate/unchanged, workspace-scoped and exhaustive de-duplication, restore conflict checks, explicit user expiry preservation, expired-restore rejection, and validation of secondary persisted fields (sourceId in queries).
- 185 new memory tests cover policy, contribute, correction, lifecycle, query, quota, retention and purge operations.
- Full suite of 2147 tests passes; `flutter analyze` shows only the known pre-existing info-level `prefer_initializing_formals`.

### 3. Why It Changed
- W2 Memory domain service: provides the shared-memory foundation for agent tools, retrieval, and UI features that need persistent user memory across sessions.

### 4. Files Affected
- Added: `lib/core/memory/memory_errors.dart`, `memory_models.dart`, `memory_policy.dart`, `memory_service.dart`, `memory_service_contribute.dart`, `memory_service_lifecycle.dart`, `memory_service_query.dart`, `memory_service_retention.dart`, `memory_policy_test.dart`, `memory_service_contribute_test.dart`, `memory_service_correction_test.dart`, `memory_service_lifecycle_test.dart`, `memory_service_query_test.dart`, `memory_service_retention_test.dart`, `memory_service_test_support.dart`
- Modified: `lib/core/services/service_providers.dart`, `pubspec.yaml`, `pubspec.lock`
- Tests: all new `test/core/memory/*_test.dart` files

### 5. Testing
- `flutter analyze` -> only the pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`.
- `flutter test test/core/memory` -> 185 tests passed.
- `flutter test` (full suite) -> 2147 tests passed.

### 6. Known Limitations / Follow-ups
- DB unique partial indexes for active key/hash (needs later migration; W1 owns schema) and Unicode normalization.

## [1.3.0-dev.34] - Memory Data Foundation

### 1. Date
2026-12-23

### 2. What Changed
- Added the M6 shared-memory schema: `memory_items`, `memory_tags`, `memory_links` and `memory_events` tables. Every memory has a kind, an optional topic key, a bounded value, a mandatory source (type, id, label), an origin (`user`/`agent`), a sensitivity level (`normal`/`sensitive`/`restricted`), a confidence, a revision and a content hash, plus soft delete, expiry and last-access timestamps.
- Added a v8 -> v9 additive migration that only creates the four tables and their seven indexes (two partial). Every existing row is preserved and the v1-v8 path is unchanged.
- Added typed `MemoryItemDao`, `MemoryTagDao`, `MemoryLinkDao` and `MemoryEventDao` with bounded, indexed reads and cascade-aware deletes, plus their Riverpod providers.

### 3. Why It Changed
- Every later M6 Shared Memory workstream (domain service, contributors, retrieval, tools, prompt integration, UI) depends on this durable, tested schema (M6 plan workstream W1).

### 4. Files Affected
- Added: `lib/core/database/tables/memory_{items,tags,links,events}_table.dart`, `lib/core/database/daos/memory_{item,tag,link,event}_dao.dart` (with generated parts), `test/helpers/schema_v8_downgrade.dart` usage in the new migration test.
- Modified: `lib/core/database/app_database.dart`, `app_database.g.dart`, `lib/core/database/database_providers.dart`, `CHANGELOG.md`
- Tests: `test/core/database/migration_v9_test.dart`, `memory_item_dao_test.dart`, `memory_tag_dao_test.dart`, `memory_link_dao_test.dart`, `memory_event_dao_test.dart`; existing schema-version assertions updated from 8 to 9.

### 5. Testing
- `flutter analyze` -> only the pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`.
- `flutter test` -> 1962 tests passed (69 new memory tests), re-run by the CEO on the branch before merge.

## [1.3.0-dev.33] - Finance Verification Fixes

### 1. Date
2026-12-23

### 2. What Changed
- Bound accepted money amounts (`FinanceService.maxAmountMinor`) in the service and in the finance tool schemas, made the budget percentage overflow-safe with `BigInt`, and made summary totals saturate instead of wrapping.
- Bound transaction notes to 500 characters in the service and in the UI note field.
- `deleteCategory` now soft-deletes the category's active budget in the same database transaction, and the delete dialog says so.
- Active category names are unique (trimmed, case-insensitive) for create and rename.
- The finance DAO update methods only write active rows (`deleted_at IS NULL`), closing a check-then-write race between the service guard and the write.
- A budget write is only reported as `budgetAlreadyExists` for a real UNIQUE violation; other constraint failures are storage failures.
- `listTransactions` treats non-midnight bounds as their calendar dates.

### 3. Why It Changed
- The independent M5 verification (TechLead APPROVE with minors, SecurityReliability FINDINGS) reported one Medium issue (silent integer overflow in money math) and several Low issues; these are fixed before the M5 closeout.

### 4. Files Affected
- Modified: `lib/core/finance/{finance_service,finance_service_core,finance_service_categories,finance_service_transactions,finance_summary,finance_errors}.dart`, `lib/core/database/daos/finance_{transaction,category,budget}_dao.dart`, `lib/core/ai/agent/tools/finance/{finance_tool_support,create_transaction_tool,update_transaction_tool,create_budget_tool,update_budget_tool}.dart`, `lib/features/finances/{models/finance_month_data.dart,pages/finances_page.dart,widgets/finance_transaction_sheet.dart,widgets/finance_transaction_section.dart,widgets/finance_categories_sheet.dart}`, `CHANGELOG.md`
- Tests: `test/core/finance/{finance_service_transactions,finance_service_categories,finance_summary}_test.dart`, `test/core/database/finance_transaction_dao_test.dart`, `test/core/ai/agent/tools/finance/finance_permission_matrix_test.dart`, `test/core/services/service_providers_test.dart`, `test/features/finances/finances_page_test.dart`

### 5. Testing
- `flutter analyze` -> only the pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`.
- `flutter test` -> 1893 tests passed (12 new regression tests).
- Accepted as documented limitations: the month summary reads every row of the month (fine at personal data volumes), and a transaction's kind may differ from its category's kind (categories are labels, not types).

## [1.3.0-dev.32] - Finances UI

### 1. Date
2026-12-23

### 2. What Changed
- Replaced the Finances placeholder with a working screen: month switcher (arrows and tap-to-pick month and year), per-currency summary header (income, expenses, net) with honest notices for multiple currencies and uncategorized spending, budget list with spent/limit, remaining or over, percent and progress, day-grouped transactions, and pull-to-refresh.
- Added the sheets: add/edit transaction (kind, amount, currency, category, date, note) with confirmed soft delete; budget (category, limit, currency); and category management (add, rename, confirmed delete).
- Added `FinanceController` and the Finances providers inside `lib/features/finances/`; every read and write goes through `FinanceService`, and money is formatted through the shared `Money` formatter (no floating-point money math in the UI).
- Added loading skeleton, empty state and a safe error state with retry; failures show one safe sentence and never raw exceptions, ids or paths.

### 3. Why It Changed
- M5-T4 brings the finance domain service to the user through a modern, uncluttered UI (M5 Personal Finance, plan workstream W4).

### 4. Files Affected
- Modified: `lib/features/finances/pages/finances_page.dart`, `CHANGELOG.md`
- Added: `lib/features/finances/providers/finance_providers.dart`, `models/finance_drafts.dart`, `models/finance_month_data.dart`, `utils/finance_display.dart`, `widgets/finance_{month_header,summary_section,budget_section,budget_sheet,categories_sheet,form_fields,transaction_section,transaction_sheet}.dart`
- Tests: `test/features/finances/finances_page_test.dart`, `finance_display_test.dart`

### 5. Testing
- `flutter analyze` -> only the pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`.
- `flutter test` -> 1835 tests passed (28 new Finances UI tests), re-run by the project lead on the branch after merging `main`.

## [1.3.0-dev.31] - Finance Agent Tools

### 1. Date
2026-12-23

### 2. What Changed
- Added 13 finance agent tools over `FinanceService` (`lib/core/ai/agent/tools/finance/`): safe reads (`list_finance_categories`, `list_transactions`, `summarize_spending`, `list_budgets`) and permissioned writes (`create/update/delete_transaction`, `create/update/delete_budget`, `create/update/delete_category`).
- Added `FinanceToolSupport`: bounded result formatting (row caps, note and summary truncation with explicit flags), calendar-date parsing that rejects impossible dates, and fixed, data-free mapping of typed finance errors to tool errors.
- Wired the finance tools into `toolRegistryProvider` through the existing `financeServiceProvider`. No schema, migration or UI change.

### 3. Why It Changed
- M5 Personal Finance needs the assistant to read and, with approval, change finance data through the domain service without touching the database directly (M5-T3, plan workstream W3).

### 4. Files Affected
- Added: `lib/core/ai/agent/tools/finance/*` (13 tool files, `finance_tools.dart`, `finance_tool_support.dart`)
- Modified: `lib/core/services/service_providers.dart`, `test/core/ai/agent/agent_runner_test.dart`, `CHANGELOG.md`
- Tests: `test/core/ai/agent/tools/finance/{finance_read_tools,finance_transaction_write_tools,finance_category_write_tools,finance_budget_write_tools,finance_permission_matrix,finance_tools}_test.dart`, `finance_tool_test_context.dart`

### 5. Testing
- `flutter analyze` -> only the pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`.
- `flutter test` -> 1853 tests passed (46 new finance tool tests), re-run by the project lead on the branch.

## [1.3.0-dev.30] - Finance Domain Service

### 1. Date
2026-12-23

### 2. What Changed
- Added the `Money` value object (`lib/core/finance/money.dart`): integer minor units plus an ISO 4217 currency, integer add/subtract that refuses to mix currencies, symbol-aware formatting with the correct per-currency decimal digits, and user-text parsing that returns a typed failure instead of throwing.
- Added `FinanceService` over the three finance DAOs, split into parts: validated category, transaction and budget CRUD with soft delete and restore, UTC-midnight calendar dates, one active budget per category (the partial unique index is reported as a typed error), bounded ranged reads, and typed `FinanceException` errors that never carry amounts, notes or category names.
- Added `FinanceSummary` pure calculations: income, expense and net per currency, per-category totals, budget progress (spent, remaining, percent, over-budget), and explicit incomplete-data flags for uncategorized spending and multiple currencies.
- Added `financeServiceProvider` and promoted `intl` from a transitive to a direct dependency for money formatting.

### 3. Why It Changed
- M5 Personal Finance needs one tested domain layer between the DAOs and the upcoming agent tools and Finances UI (M5-T2, plan workstream W2).

### 4. Files Affected
- Added: `lib/core/finance/money.dart`, `finance_errors.dart`, `finance_summary.dart`, `finance_service.dart` (with `_core`, `_categories`, `_transactions`, `_budgets`, `_summary` parts)
- Modified: `lib/core/services/service_providers.dart`, `lib/core/database/daos/finance_{category,transaction,budget}_dao.dart`, `pubspec.yaml`, `pubspec.lock`, `CHANGELOG.md`
- Tests: `test/core/finance/{money,finance_summary,finance_service_categories,finance_service_transactions,finance_service_budgets,finance_service_summary}_test.dart`, `finance_service_test_context.dart`, `test/core/services/service_providers_test.dart`

### 5. Testing
- `flutter analyze` -> only the pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`.
- `flutter test` -> 1807 tests passed (104 new finance tests), run on the branch.

## [1.3.0-dev.29] - Finance Data Foundation

### 1. Date
2026-12-23

### 2. What Changed
- Added the M5 finance schema: `finance_categories`, `finance_transactions` and `finance_budgets` tables. Money is stored as integers in minor units with an ISO 4217 currency code, dates use the existing UTC epoch millisecond converter, and every table supports soft delete.
- Added a v7 -> v8 migration that only creates the three tables, their indexes and seven default categories (fixed ids, `INSERT OR IGNORE`, so seeding is idempotent). Every existing row is preserved and the v1-v7 path is unchanged.
- Added bounded-query indexes: transactions by `occurred_at` and by `(category_id, occurred_at)`, categories and budgets by `deleted_at`, and a partial unique index allowing one active budget per category.
- Added typed `FinanceCategoryDao`, `FinanceTransactionDao` and `FinanceBudgetDao` with insert, byId, active list, half-open `[from, to)` range reads, `SUM` aggregates by kind and by category, soft delete and restore.

### 3. Why It Changed
- Every later M5 Personal Finance task (domain service, tools, UI) depends on a durable, tested finance schema (M5-T1, plan workstream W1).

### 4. Files Affected
- Added: `lib/core/database/tables/finance_categories_table.dart`, `finance_transactions_table.dart`, `finance_budgets_table.dart`, `lib/core/database/daos/finance_category_dao.dart`, `finance_transaction_dao.dart`, `finance_budget_dao.dart` (with generated parts), `test/helpers/schema_v8_downgrade.dart`
- Modified: `lib/core/database/app_database.dart`, `app_database.g.dart`, `CHANGELOG.md`
- Tests: `test/core/database/finance_migration_test.dart`, `finance_category_dao_test.dart`, `finance_transaction_dao_test.dart`, `finance_budget_dao_test.dart`; existing schema-version assertions updated from 7 to 8.

### 5. Testing
- `flutter analyze` -> only the pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`.
- `flutter test` -> 1703 tests passed (51 finance tests), run on the branch.

## [1.3.0-dev.28] - Research Verification Fixes

### 1. Date
2026-12-23

### 2. What Changed
- Hardened HTML extraction against pathological markup: a bounded pre-scan (256 nesting levels, 200,000 tags) rejects abusive pages before parsing, and the text walk is iterative so deep documents cannot overflow the stack; over-budget pages return an empty, truncated result.
- Mapped a malformed redirect `Location` to the typed `invalidUrl` failure instead of an uncaught `FormatException`.
- Dropped sensitive headers (`authorization`, `cookie`, `proxy-authorization`) on any origin change - scheme, host or port - including an https-to-http downgrade on the same host; an explicit default port still equals an implicit one.
- Extended the address policy to block IPv4-translated `::ffff:0:0:0/96` (embedded IPv4 classified), local-use NAT64 `64:ff9b:1::/48`, deprecated site-local `fec0::/10` and Teredo `2001::/32`.
- Capped every URL field (requested, final, result) at 2,048 characters and sanitized title and snippet fields in research tool output; untrusted-content delimiter markers are stripped case-insensitively.
- Renamed `webSearchProviderProvider` to `webSearchProvider` and aligned the search provider's default result count (10) with the tool maximum.

### 3. Why It Changed
- Independent M4 verification (QA, TechLead, SecurityReliability) found these robustness and hardening gaps; they are fixed before the M4 closeout (M4-T5).

### 4. Files Affected
- Modified: `lib/core/research/html_content_extractor.dart`, `lib/core/research/web_page_fetcher.dart`, `lib/core/research/address_policy.dart`, `lib/core/research/web_search.dart`, `lib/core/ai/agent/tools/research/research_tool_support.dart`, `lib/core/ai/agent/tools/research/web_search_tool.dart`, `lib/core/services/service_providers.dart`, `docs/architecture/RESEARCH_DESIGN.md`, `CHANGELOG.md`
- Tests: `test/core/research/html_content_extractor_test.dart`, `web_page_fetcher_test.dart`, `address_policy_test.dart`, `web_search_test.dart`, `test/core/ai/agent/tools/research/read_webpage_tool_test.dart`, `web_search_tool_test.dart`

### 5. Testing
- `flutter analyze` -> only the pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`.
- `flutter test` -> 1652 tests passed (offline; fake HTTP and DNS only).

## [1.3.0-dev.27] - Research End-to-End Tests and Documentation

### 1. Date
2026-12-23

### 2. What Changed
- Added an end-to-end research test that builds the real stack (fetcher over fake HTTP and DNS, search provider, extractor, source reader, service, research tools and the real `ToolExecutor` with the default permission policy) and proves approved search and read flows, denied and unapproved calls performing no request, and safe failures for redirects to private and loopback addresses.
- Documented the research domain in a new `docs/architecture/RESEARCH_DESIGN.md` (layers, trust boundaries, permission model, limits, testing strategy, known limitations, non-goals) and added the Research and Web Tools status to the README.

### 3. Why It Changed
- M4 needs end-to-end evidence with the fake network and written documentation before its closeout (M4-T4a, plan workstream W4).

### 4. Files Affected
- Modified: `README.md`, `CHANGELOG.md`
- Added: `docs/architecture/RESEARCH_DESIGN.md`, `test/core/ai/agent/tools/research/research_end_to_end_test.dart`

### 5. Testing
- `flutter analyze` -> only the pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`.
- `flutter test test/core/ai/agent/tools/research/research_end_to_end_test.dart` -> 8 tests passed (offline with fake HTTP and DNS).

## [1.3.0-dev.26] - Research Agent Tools

### 1. Date
2026-12-23

### 2. What Changed
- Added the M4 research agent tools: a `ResearchService` that composes the key-free search provider and the source reader; a `web_search` tool returning bounded, normalized results with their URLs and structured source records; and a `read_webpage` tool returning extracted page text with its source record (requested and final URL, fetch time, truncation flag).
- Both tools declare `external` risk (explicit per-call approval) and no side effects, honor task cancellation before the network step, and map every fetch failure kind to a fixed safe message without host, address or socket detail.
- Fetched page text is wrapped in explicit untrusted-content delimiters with a never-follow-instructions notice; embedded delimiter text and control characters are stripped, and output lengths are capped with truncation reported.
- Registered the research tools in the agent tool registry and added Riverpod providers for the research HTTP client, host resolver, SSRF-safe fetcher, search provider, source reader and service.

### 3. Why It Changed
- M4 (Internet Research) needs the assistant to search the web and read pages safely, with retained sources and external-action permissions (M4-T3, plan workstream W3).

### 4. Files Affected
- Added: `lib/core/research/research_service.dart`, `lib/core/ai/agent/tools/research/research_tool_support.dart`, `research_tools.dart`, `web_search_tool.dart`, `read_webpage_tool.dart`
- Modified: `lib/core/services/service_providers.dart`, `test/core/ai/agent/agent_runner_test.dart`, `test/core/research/research_test_fakes.dart`, `test/core/services/service_providers_test.dart`, `CHANGELOG.md`
- Tests: `test/core/research/research_service_test.dart`, `test/core/ai/agent/tools/research/research_tool_test_support.dart`, `research_tools_test.dart`, `web_search_tool_test.dart`, `read_webpage_tool_test.dart`

### 5. Testing
- `flutter analyze` -> only the pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`.
- `flutter test` -> full suite passed (1625 tests, including 53 new tests; all offline with fake HTTP, DNS, search provider and research service).

## [1.3.0-dev.25] - Research Search and Extraction

### 1. Date
2026-12-23

### 2. What Changed
- Added the M4 search and extraction layer under `lib/core/research/`: a provider-neutral `WebSearchProvider` with normalized immutable results (`title`, `url`, `snippet`) and a free, key-free DuckDuckGo HTML adapter reached through the SSRF-safe fetcher; an `HtmlContentExtractor` that drops scripts, styles, navigation and other chrome, prefers `<article>`/`<main>`, normalizes text, caps it at 20k characters and returns safe empty content for malformed or empty pages; and an immutable `ResearchSourceRecord` (query, title, requested and final URL, snippet, fetch time, truncation flag, content) built by `ResearchSourceReader`.
- Search result links are unwrapped from DuckDuckGo redirects, advertisements and malformed entries are dropped, and search or page failures remain the typed `FetchException`s of the fetch layer with fixed, non-leaking messages.
- Added `html` as a direct dependency.

### 3. Why It Changed
- M4 (Internet Research) needs normalized search results and main-content extraction with source tracking before the agent tools are wired in W3 (M4-T2 / W2).

### 4. Files Affected
- Added: `lib/core/research/html_content_extractor.dart`, `research_source.dart`, `web_search.dart`
- Modified: `pubspec.yaml`, `pubspec.lock`, `CHANGELOG.md`
- Tests: `test/core/research/html_content_extractor_test.dart`, `research_source_test.dart`, `web_search_test.dart`

### 5. Testing
- `flutter analyze` -> only the pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`.
- `flutter test` -> full suite passed (1572 tests, including 30 new research tests; all offline with fake HTTP and DNS).

## [1.3.0-dev.24] - Research Network Foundation

### 1. Date
2026-12-23

### 2. What Changed
- Added the M4 research network foundation under `lib/core/research/`: an injectable `ResearchHttpClient` abstraction with a `package:http` adapter (single GET, no automatic redirects), an injectable `HostResolver` with a `dart:io` implementation, an `AddressPolicy` that allows only globally routable unicast addresses, and a `WebPageFetcher` with SSRF guards (http/https only, no embedded credentials, every hop re-checked), manual redirects (max 5, sensitive headers dropped across hosts), a total request timeout, a response-size cap and a text-only content-type allowlist.
- Fetch failures are typed `FetchException`s with fixed messages that never include the host, address or socket error.
- Added `http` as a direct dependency and the Android `INTERNET` permission.

### 3. Why It Changed
- M4 (Internet Research) needs one safe network entry point before search providers, HTML extraction and agent tools are built on it (M4-T1, plan workstream W1).

### 4. Files Affected
- Added: `lib/core/research/address_policy.dart`, `fetch_result.dart`, `host_resolver.dart`, `research_http_client.dart`, `web_page_fetcher.dart`
- Modified: `pubspec.yaml`, `pubspec.lock`, `android/app/src/main/AndroidManifest.xml`, `CHANGELOG.md`
- Tests: `test/core/research/address_policy_test.dart`, `research_http_client_test.dart`, `research_test_fakes.dart`, `web_page_fetcher_test.dart`

### 5. Testing
- `flutter analyze` -> only the pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`.
- `flutter test` -> full suite passed (1542 tests, including 44 new research tests; all offline with fake HTTP and DNS).

## [1.3.0-dev.23] - M3 Verification Findings

### 1. Date
2026-12-23

### 2. What Changed
- Planner event and to-do edits now re-derive linked reminder notifications, so a parent title change reaches the pending notification without an app restart.
- `SchedulingTime` resolves `tz.local` lazily, so a time-zone change applied on resume is honored by recurrence expansion and agenda grouping; an explicitly injected zone is still kept.
- Wall-clock helpers keep seconds and milliseconds, so a recurring series starting at 09:30:45 keeps :45 and includes its start-day occurrence.
- `sweepDelivered` keeps due reminders when notification permission is missing instead of marking them delivered; an unsupported platform still retires them.
- Only a user-initiated reminder change (the Planner) may request notification or exact-alarm permission; agent tool calls schedule silently and inexactly.
- The upcoming agenda includes in-progress events (single and recurring) without duplicating finished ones.
- Time-zone detection failures are logged instead of swallowed, and one touched test file was formatted.

### 3. Why It Changed
- Independent M3 verification (QA, TechLead, SecurityReliability) found five low-severity reliability issues, an agenda gap and two minor quality items; this closes them before the M3 closeout.

### 4. Files Affected
- Modified: `lib/core/database/daos/schedule_event_dao.dart`, `lib/core/notifications/device_time_zone.dart`, `lib/core/notifications/reminder_notification_service.dart`, `lib/core/scheduling/scheduling_time.dart`, `lib/core/scheduling/upcoming_agenda.dart`, `lib/core/services/service_providers.dart`, `lib/features/planner/providers/planner_providers.dart`, `CHANGELOG.md`
- Tests: `test/core/scheduling/*`, `test/core/notifications/*`, `test/core/database/schedule_event_dao_test.dart`, `test/core/database/todo_item_dao_test.dart`, `test/core/ai/agent/tools/scheduling/scheduling_notification_integration_test.dart`, `test/features/planner/planner_notification_integration_test.dart`

### 5. Testing
- `flutter analyze` -> only the pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`.
- `flutter test` -> full suite passed (1498 tests, including regression tests for every fix).

## [1.3.0-dev.22] - Planner Notification Integration

### 1. Date
2026-12-23

### 2. What Changed
- The Planner now updates platform notifications on every mutation, with the same rules as the scheduling agent tools: creating, editing or deleting a reminder calls `handleReminderChanged` for it, and deleting an event or to-do or completing a to-do reconciles the linked reminders.
- A notification failure is logged with `debugPrint` and never breaks a Planner action that already committed; the next reconcile (startup or resume) repairs any missed notification.

### 3. Why It Changed
- The last M3 integration gap: the notification service was wired to the agent tools but not to the Planner UI, so reminders created or changed there only notified after the next app start (M3-T4d).

### 4. Files Affected
- Modified: `lib/features/planner/providers/planner_providers.dart`, `CHANGELOG.md`
- Tests: `test/features/planner/planner_notification_integration_test.dart`

### 5. Testing
- `flutter analyze` -> only the pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`.
- `flutter test` -> full suite passed (1481 tests, including 9 new Planner notification tests; 6 of them fail without the fix).

## [1.3.0-dev.21] - Planner Review Fixes

### 1. Date
2026-12-23

### 2. What Changed
- Fixed the silent no-op when clearing a to-do due date (`SchedulingService.updateTodo` gained an explicit `clearDueAt` flag) and caught a failed draft load with one safe sentence.
- Added an "Overdue" group for past-dated open to-dos and a "Later" group for dated to-dos the bounded agenda drops; overdue and Later rows show the due date, and undated to-dos stay ordered by creation time.
- Made recurring edit/delete explicitly whole-series ("Edit series", "Delete series?"), and the completion Undo message now says linked reminders stay disabled.
- Moved the remaining direct to-do DAO read behind `SchedulingService.listOpenTodos()` (with the open filter in the DAO query), removed the duplicate planner provider and time-zone guard, and made the agenda lazy, refreshed on pull-to-refresh and resume, DST-safe in its day labels, and consistent with the injected clock and the platform 24-hour preference.

### 3. Why It Changed
- Independent reviews of the planner UI (M3-T5) found one silent-failure bug and several quality gaps; this entry records their fixes (M3-T5b/M3-T5c) before M3 verification.

### 4. Files Affected
- Modified: `lib/features/planner/**` (page, providers, model, display utils, agenda view, date-time field, item sheet, item tile), `lib/core/scheduling/scheduling_service_todos.dart`, `lib/core/database/daos/todo_item_dao.dart`, `CHANGELOG.md`
- Tests: `test/features/planner/`, `test/core/scheduling/scheduling_service_todos_test.dart`, `test/core/database/todo_item_dao_test.dart`

### 5. Testing
- `flutter analyze` -> only the pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`.
- `flutter test` -> branch suite passed (1429 tests); the combined M3-T4c + M3-T5c branches passed too (1472 tests, independently re-run by the project lead).

## [1.3.0-dev.20] - Reminder Notification Integration and Hardening

### 1. Date
2026-12-23

### 2. What Changed
- Connected reminder notifications to the scheduling agent tools: creating, updating or deleting a reminder schedules or cancels its notification immediately, and deleting an event or to-do or completing a to-do reconciles the linked reminders.
- Applied the device time zone at startup and on resume inside the notification queue (new `flutter_timezone` dependency), with reconcile retried after a permission or zone change.
- Hardened delivery: background reconciles never open the Android exact-alarm settings and fall back to inexact alarms, a due reminder whose alarm is still pending is no longer cancelled by reconcile, fired reminders are retired at startup, due and upcoming lists are paged with keyset cursors, and a failed initialization retries on resume. All platform calls are serialized through one queue.
- Added a monochrome notification icon and removed the unused exact-alarm capability from the gateway contract.

### 3. Why It Changed
- The M3-T4 notification subsystem was never invoked, so reminders never notified end to end. Independent reviews of the integration also found reconcile, permission, paging and delivery defects; this entry records their fixes (M3-T4b/M3-T4c).

### 4. Files Affected
- Modified: `lib/core/notifications/notification_gateway.dart`, `lib/core/notifications/flutter_local_notifications_gateway.dart`, `lib/core/notifications/reminder_notification_service.dart`, `lib/core/database/daos/reminder_dao.dart`, `lib/core/services/service_providers.dart`, the scheduling write tools and support, `lib/main.dart`, `pubspec.yaml`, `pubspec.lock`, generated plugin registrants, `CHANGELOG.md`
- Added: `lib/core/notifications/device_time_zone.dart`, `android/app/src/main/res/drawable/ic_notification.xml`
- Tests: `test/core/notifications/`, `test/core/database/reminder_dao_test.dart`, `test/core/ai/agent/tools/scheduling/`

### 5. Testing
- `flutter analyze` -> only the pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`.
- `flutter test` -> branch suite passed (1433 tests); the combined M3-T4c + M3-T5c branches passed too (1472 tests, independently re-run by the project lead).
- No real-device test; exact-alarm, permission-dialog and notification-icon behavior on hardware remain unverified.

## [1.3.0-dev.19] - Planner Agenda UI

### 1. Date
2026-12-22

### 2. What Changed
- Replaced the Planner placeholder with the real planner screen over `SchedulingService` and `UpcomingAgenda`: upcoming items grouped by day ("Today", "Tomorrow", weekday) with an All / Events / Reminders / To-dos filter.
- Added create and edit through one quick-add sheet per kind (event with start/end and a simple repeat, reminder with trigger and parent context, to-do with an optional due date), to-do completion with an Undo snackbar, and confirmed delete.
- A linked reminder is its own row with the parent item as a subtitle, never a duplicate row; undated open to-dos stay reachable under "Anytime"; empty, loading-skeleton and one-sentence safe error states replace raw exceptions.
- Added Riverpod providers and a planner controller in `lib/features/planner/providers/planner_providers.dart`.
- Still open after this entry: a review round covers clearing a to-do due date (currently a silent no-op), visibility of past-dated items, recurring-series edit/delete wording, undo of a completion that has linked reminders, and moving the remaining direct DAO read behind the service; tracked as M3-T5b.

### 3. Why It Changed
- The scheduling domain was only reachable through the agent and the Planner page was a placeholder; this makes the merged scheduling foundation usable by the user and completes M3's UI workstream.

### 4. Files Affected
- Modified: `lib/features/planner/pages/planner_page.dart`, `CHANGELOG.md`
- Added: `lib/features/planner/models/planner_item.dart`, `lib/features/planner/providers/planner_providers.dart`, `lib/features/planner/utils/planner_display.dart`, `lib/features/planner/widgets/planner_agenda_view.dart`, `lib/features/planner/widgets/planner_date_time_field.dart`, `lib/features/planner/widgets/planner_item_fields.dart`, `lib/features/planner/widgets/planner_item_sheet.dart`, `lib/features/planner/widgets/planner_item_tile.dart`
- Added: `test/features/planner/planner_display_test.dart`, `test/features/planner/planner_page_test.dart`

### 5. Testing
- `flutter analyze` → one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`; no new issues.
- `flutter test test/features/planner` → 21 tests passed (implementer).
- `flutter test` → the full suite passed on the combined M3-T4 + M3-T5 branches (1390 tests, independently re-run by the project lead).

## [1.3.0-dev.18] - Local Reminder Notifications

### 1. Date
2026-12-22

### 2. What Changed
- Added `flutter_local_notifications` 23.2.0 for local reminder notifications on Android and iOS.
- Added `NotificationGateway` (schedule, cancel, cancel-by-id-set, pending ids, duplicate-free reconcile) with a fake for tests, and `FlutterLocalNotificationsGateway`, the Android/iOS adapter. Other platforms report unsupported and every operation becomes a no-op, so the planner stays usable with notifications disabled.
- Added `ReminderNotificationService`: stable per-reminder notification ids prevent duplicates, at most the 50 nearest reminders are scheduled (under the iOS 64 pending limit), permission is requested only when a reminder needs scheduling, and exact alarms are used when Android grants them (inexact otherwise).
- Wired gateway initialization, startup reconciliation and resume-time time-zone detection in `main.dart`.
- Android: compileSdk 37, core-library desugaring, scheduled/boot receivers, boot and exact-alarm permissions. iOS: notification-center delegate in `AppDelegate`.
- Added fake-gateway tests for scheduling, cancellation, duplicate prevention, reconciliation bounds, permission behavior and time-zone changes.
- Still open after this entry: reminder create/update/delete/complete paths (planner and agent tools) must call the service, and a review round covers reconcile, permission and delivery hardening; tracked as M3-T4b.

### 3. Why It Changed
- M3 needs reminders to fire locally on the supported platforms without duplicates, behind a testable gateway that keeps domain logic independent of the plugin.

### 4. Files Affected
- Added: `lib/core/notifications/notification_gateway.dart`, `lib/core/notifications/notification_ids.dart`, `lib/core/notifications/reminder_notification_service.dart`, `lib/core/notifications/flutter_local_notifications_gateway.dart`
- Added: `test/core/notifications/` (8 test and support files)
- Modified: `pubspec.yaml`, `pubspec.lock`, `lib/main.dart`, `android/app/build.gradle.kts`, `android/app/src/main/AndroidManifest.xml`, `ios/Runner/AppDelegate.swift`, generated plugin registrants, `CHANGELOG.md`

### 5. Testing
- `flutter analyze` → one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`; no new issues.
- `flutter test` → the full suite passed on the combined M3-T4 + M3-T5 branches (1390 tests, independently re-run by the project lead).
- No real-device test; platform behavior on hardware remains unverified.

## [1.3.0-dev.17] - Scheduling Agent Tools

### 1. Date
2026-12-22

### 2. What Changed
- Added 14 scheduling agent tools over `SchedulingService`: bounded reads (`list_upcoming`, `read_event`, `read_reminder`, `read_todo`) and permissioned writes (`create_event`, `update_event`, `delete_event`, `create_reminder`, `update_reminder`, `delete_reminder`, `create_todo`, `update_todo`, `complete_todo`, `delete_todo`).
- Read tools are `safe` and never mutate; write tools are `destructive`, declare their reversibility, and check cancellation before writing.
- Tool outputs are bounded (text caps, agenda limit) and domain validation errors become structured, id-free tool errors.
- Registered the tools in `toolRegistryProvider` next to the Notes tools, and added `schedulingServiceProvider`, which loads the IANA time-zone database on first use when startup has not.
- Scheduling writes use the existing permission, tool-call audit, validation and cancellation paths but are not journaled for reversal like Notes writes; that needs a follow-up in the scheduling domain service.
- No database schema change and no new dependency.

### 3. Why It Changed
- M3-T3 gives the agent a validated way to read and change the user's schedule through the domain service instead of touching the DAOs directly.

### 4. Files Affected
- Added: `lib/core/ai/agent/tools/scheduling/` (14 tool files, `scheduling_tool_support.dart`, `scheduling_tools.dart`).
- Added: `test/core/ai/agent/tools/scheduling/` (5 test files).
- Modified: `lib/core/services/service_providers.dart`, `test/core/ai/agent/agent_runner_test.dart`.

### 5. Testing
- `flutter analyze` → one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`; no new issues.
- `flutter test` → 1341 tests passed (independently re-run by the project lead on the PR branch).
- `flutter test test/core/ai/agent/tools/scheduling` → 58 tests passed.

## [1.3.0-dev.16] - Scheduling Domain Service

### 1. Date
2026-12-22

### 2. What Changed
- Added `SchedulingService`, the domain service over the scheduling DAOs for events, reminders and todos: trimmed-title validation, UTC instant storage, recurrence-rule validation, soft delete and restore, and the parent-reminder lifecycle (deleting or completing a parent disables its linked reminders; restore does not resurrect them).
- Added bounded recurrence expansion and the upcoming-agenda aggregation (`UpcomingItem`, `getUpcoming`): a 90-day horizon clamp, at most 100 occurrences per series, ordering by instant then kind then id, and a capped result limit.
- All invalid input surfaces as `SchedulingValidationException` with a safe message.
- Added unit tests for validation, UTC storage, lifecycle side effects, agenda ordering, range exclusion, limits and DST-correct recurrence.
- No database schema change, no new dependency, no UI, agent-tool or notification code.

### 3. Why It Changed
- M3's planner UI, agent tools and reminder notifications need one validated, testable domain service instead of talking to the DAOs directly.

### 4. Files Affected
- Added: `lib/core/scheduling/scheduling_service.dart`, `lib/core/scheduling/scheduling_service_core.dart`, `lib/core/scheduling/scheduling_service_events.dart`, `lib/core/scheduling/scheduling_service_reminders.dart`, `lib/core/scheduling/scheduling_service_todos.dart`, `lib/core/scheduling/upcoming_agenda.dart`
- Added: `test/core/scheduling/scheduling_service_test_context.dart`, `test/core/scheduling/scheduling_service_events_test.dart`, `test/core/scheduling/scheduling_service_event_updates_test.dart`, `test/core/scheduling/scheduling_service_reminders_test.dart`, `test/core/scheduling/scheduling_service_reminder_updates_test.dart`, `test/core/scheduling/scheduling_service_todos_test.dart`, `test/core/scheduling/scheduling_service_lifecycle_test.dart`, `test/core/scheduling/upcoming_agenda_test.dart`, `test/core/scheduling/upcoming_agenda_sources_test.dart`
- Modified: `CHANGELOG.md`

### 5. Testing
- `flutter analyze` → one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`; no new issues.
- `flutter test` → 1283 tests passed (independently re-run by the project lead).

## [1.3.0-dev.15] - Scheduling Time Engine and Recurrence

### 1. Date
2026-12-22

### 2. What Changed
- Added the scheduling time engine: `SchedulingTime` converts between UTC instants and local wall-clock in an injectable IANA zone, and its wall-clock helpers preserve the clock time across DST transitions.
- Added bounded recurrence expansion: `RecurrenceRule.parse` accepts a strict iCalendar subset (`FREQ` DAILY/WEEKLY/MONTHLY, `INTERVAL`, `COUNT`, UTC `UNTIL`, weekly `BYDAY`) and rejects anything else with `SchedulingValidationException`; `expandOccurrences` returns ordered, DST-correct occurrences in `[from, to)` with a result limit and a hard iteration cap.
- Added the `timezone` dependency (`^0.11.2`) for IANA time-zone data.
- Added unit tests for DST spring-forward and fall-back, month-end and leap-day behavior, COUNT/UNTIL/INTERVAL/BYDAY and the safety bounds.
- No database, DAO, UI, agent-tool or notification changes.

### 3. Why It Changed
- M3's domain service, agent tools, planner UI and reminder notifications all need one correct, testable source for time-zone conversion and recurrence expansion.

### 4. Files Affected
- Added: `lib/core/scheduling/scheduling_errors.dart`, `lib/core/scheduling/scheduling_time.dart`, `lib/core/scheduling/recurrence.dart`, `test/core/scheduling/scheduling_time_test.dart`, `test/core/scheduling/recurrence_test.dart`
- Modified: `pubspec.yaml`, `pubspec.lock`, `CHANGELOG.md`

### 5. Testing
- `flutter analyze` → one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`; no new issues.
- `flutter test` → 1185 tests passed (independently re-run by the project lead).

## [1.3.0-dev.14] - Scheduling Data Foundation

### 1. Date
2026-12-22

### 2. What Changed
- Added the scheduling data foundation: `schedule_events`, `todo_items`, and `reminders` Drift tables, a v6 → v7 migration that only adds tables and preserves existing data, three typed DAOs, and the UTC epoch millisecond timestamp converter.
- Registered the new tables, DAOs and scheduling indexes in `AppDatabase`; the schema version is now 7.
- Added DAO, converter and migration tests; updated existing schema-version assertions from 6 to 7.

### 3. Why It Changed
- M3 (Scheduling and Reminders) needs persistent, time-zone-safe storage before its domain service, agent tools, UI and local notifications.

### 4. Files Affected
- Added: `lib/core/database/converters/utc_epoch_millis_converter.dart`, `lib/core/database/tables/schedule_events_table.dart`, `lib/core/database/tables/todo_items_table.dart`, `lib/core/database/tables/reminders_table.dart`, `lib/core/database/daos/schedule_event_dao.dart`, `lib/core/database/daos/todo_item_dao.dart`, `lib/core/database/daos/reminder_dao.dart` (each with generated code), `test/core/database/utc_epoch_millis_converter_test.dart`, `test/core/database/schedule_event_dao_test.dart`, `test/core/database/todo_item_dao_test.dart`, `test/core/database/reminder_dao_test.dart`, `test/core/database/scheduling_migration_test.dart`, `test/helpers/schema_v7_downgrade.dart`
- Modified: `lib/core/database/app_database.dart` (with generated code), `test/core/database/schema_v6_test.dart`, `test/core/database/notes_migration_test.dart`, `test/core/database/file_snapshot_migration_test.dart`, `CHANGELOG.md`

### 5. Testing
- `flutter analyze` → one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`; no new issues.
- `flutter test` → 1137 tests passed (independently re-run by the project lead).

## [1.3.0-dev.13] - Notes Library UI

### 1. Date
2026-12-22

### 2. What Changed
- Replaced the Library placeholder with a Notes library: active notes listed newest update first, search, create, edit, and confirmed soft delete.
- Added `NoteEditorPage`, `NoteTile`, Library Riverpod providers and `NotesLibraryController`, and note display helpers under `lib/features/library/`.
- Added widget and unit tests under `test/features/library/`.
- No schema change, no new dependency, and no agent/tool/chat changes.

### 3. Why It Changed
- Library was a placeholder; users need to browse and manage their locally stored notes.

### 4. Files Affected
- Added: `lib/features/library/pages/note_editor_page.dart`, `lib/features/library/providers/library_providers.dart`, `lib/features/library/utils/note_display.dart`, `lib/features/library/widgets/note_tile.dart`, `test/features/library/library_page_test.dart`, `test/features/library/note_display_test.dart`, `test/features/library/note_editor_page_test.dart`
- Modified: `lib/features/library/pages/library_page.dart`, `CHANGELOG.md`

### 5. Testing
- `flutter analyze` → one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`; no new issues.
- `flutter test` → 1070 tests passed.

## [1.3.0-dev.12] - Application Identity Rename

### 1. Date
2026-12-15

### 2. What Changed
- Renamed the application identifier from `com.example.latentspace` to `com.latentspace.app`.
- Android: updated `namespace` and `applicationId`, and moved the Kotlin sources to `android/app/src/main/kotlin/com/latentspace/app/` with matching package declarations.
- iOS/macOS: updated the Runner and RunnerTests bundle identifiers; macOS copyright now reads LatentSpace.
- Linux: updated `APPLICATION_ID`. Windows: replaced the generic `com.example` company and copyright metadata with LatentSpace branding.
- Updated active documentation and test fixtures to the new application sandbox path.
- Unchanged on purpose: the Dart package name in `pubspec.yaml`, the `com.latentspace/...` MethodChannel/EventChannel names, the database schema, and the app version.
- Android treats the new application ID as a separate app: existing data under `/data/user/0/com.example.latentspace/` is not inherited automatically, and no automatic migration is implemented.

### 3. Why It Changed
- The previous identifier used the placeholder `com.example` namespace, which is not a real application identity.

### 4. Files Affected
- Modified: `README.md`, `CHANGELOG.md`, `android/app/build.gradle.kts`, `docs/architecture/AI_RUNTIME_DESIGN.md`, `docs/architecture/APPLICATION_ARCHITECTURE.md`, `ios/Runner.xcodeproj/project.pbxproj`, `lib/core/ai/runtime/engines/litert/litert_engine.dart`, `linux/CMakeLists.txt`, `macos/Runner.xcodeproj/project.pbxproj`, `macos/Runner/Configs/AppInfo.xcconfig`, `test/core/ai/runtime/litert_engine_test.dart`, `test/features/testing/ai_runtime_test_deduplication_test.dart`, `test/features/testing/ai_runtime_test_screen_test.dart`, `windows/runner/Runner.rc`
- Renamed: `android/app/src/main/kotlin/com/example/latentspace/{MainActivity,InferenceChannelHandler,ModelImportChannelHandler}.kt` → `android/app/src/main/kotlin/com/latentspace/app/`

### 5. Testing
- `flutter analyze` → one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287`; no new issues.
- `flutter test` → 353 tests passed.
- `flutter build apk --debug` → succeeded. Verified with `apkanalyzer`: application ID `com.latentspace.app`, manifest package `com.latentspace.app`, activity `com.latentspace.app.MainActivity`, and no `com.example` classes in the DEX.
- iOS, macOS, Windows, and Linux builds were not run on this Linux host because their toolchains are unavailable or incomplete.

## [1.3.0-dev.11] - Startup Task Recovery

### 1. Date
2026-12-15

### 2. What Changed
- `main()` now runs `RecoveryService.recoverInterruptedTasks()` right after the database opens. Tasks left `queued`, `running`, or `waiting_permission` by a previous process are marked `interrupted` with a `TASK_INTERRUPTED` event, so they no longer block new tasks.
- Recovery is failure-safe: an exception is logged and the app still starts.
- Added recovery tests proving cancelled tasks are untouched and that a recovered task no longer blocks starting a new one.

### 3. Why It Changed
- The single active Agent Task slot is enforced from storage. Without startup recovery, a task orphaned by a process kill permanently blocked every new task until the database was cleared by hand.
- No automatic continuation of interrupted actions is attempted; they remain retryable from the existing UI.

### 4. Files Affected
- Modified: `lib/main.dart`, `test/core/services/recovery_service_test.dart`, `CHANGELOG.md`

### 5. Testing
- `flutter analyze` → no errors or warnings; one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287` (file not touched by this change).
- `flutter test` → 353 tests passed.
- `flutter build apk --debug` → succeeded.
- The `main()` wiring is code-reviewed only; it is not exercised by widget tests.

## [1.3.0-dev.10] - Compact Permission Preset Picker

### 1. Date
2026-12-14

### 2. What Changed
- Replaced the filled permission dropdown with a compact picker. The current preset is now quiet text plus a small chevron at the right edge of the label line, instead of a fixed 250 px tinted control that was wider than the setting label.
- The whole permission row is the menu anchor, so tapping the label, the current preset, or the explanation opens the menu. This keeps the touch target large without enlarging the control.
- The menu opens below the row and stays inside the screen: it is sized to its content, uses a rounded surface with a hairline border, shows a checkmark and primary color on the selected preset, and keeps 44 px items. On narrow rows the label and value stack, and the menu still fits.
- Removed the unused fixed-width wrapper and the `DropdownButton` styling; the preset labels, persisted runtime modes, and safety behavior are unchanged.

### 3. Why It Changed
- The dropdown card dominated the row and looked heavier than the setting it belonged to. A row-level picker keeps the label in charge and matches the flat settings list.

### 4. Files Affected
- Modified: `lib/features/settings/widgets/permission_preset_setting.dart`
- Tests: `test/features/settings/settings_page_test.dart` (no `DropdownButton` remains, the whole row opens the menu, exactly three preset items, selected value shown in the row)
- Verified visually with temporary light/dark captures at 760×1400 and 420×1000 (symbol and Roboto fonts loaded): the value no longer outweighs the label, the menu opens clear of the row and screen edges, and narrow rows stack without overflow. Temporary captures were removed afterwards.

### 5. Testing
- `flutter analyze` → no errors or warnings; one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287` (file not touched by this change).
- `flutter test -j 1` → 350 tests passed.

## [1.3.0-dev.9] - Assistant Chrome, Today's Focus, and Searchable Settings

### 1. Date
2026-12-14

### 2. What Changed
- Assistant panel: removed the whole chat header (title, "On-device assistant" subtitle, gradient icon, New Chat, Close). The sheet handle is now the only chrome; closing happens by dragging the handle down or tapping the dimmed backdrop. The conversation list keeps its new top padding and the empty state starts at the top of the panel, and error banner spacing was adjusted now that nothing sits above it.
- Assistant sessions: opening the assistant from the global action (navigation bar, rail, or the Home assistant entry) now starts a fresh conversation only when the panel is genuinely closed. Opening it while already open never resets it, and a busy run (streaming reply or active agent task) is never discarded or reported as an error. Recent Chats still opens the selected saved conversation, and rebuilds, layout changes, and handle drags keep the loaded conversation.
- Home: replaced the Workspace Overview / Today's Focus count summary with a real-data "Today's Focus" list after the welcome header. Rows come only from stored agent tasks that ended in a retryable state (`failed`, `interrupted`), using compact rows with rounded icons that open the existing task detail page. The section shows an honest empty state and an unavailable state; no events, reminders, or due dates are invented. Recent chats and recent tasks are unchanged.
- Settings: the "PERSONALIZE / Make it yours." introduction is now a working search field that filters settings by name across every section, with a clear action and a clean empty state. Settings are flat: no card outlines, no decorative bullets before section titles, hairline row dividers, and ink-based hover/focus feedback. Obvious descriptions were dropped (Task History, AI Runtime Test); safety and text-size descriptions remain.
- Settings: added a dedicated About page (app name, tagline, existing description) reachable from an "About LatentSpace" row, and removed decorative bullet markers from the shared section-header style while keeping the headings.
- Permissions: replaced the three permission cards with one "Permission preset" row and a dropdown offering exactly "Ask every time", "Ask before sensitive operations", and "Auto". The dropdown sits right-aligned on wide rows and wraps below the label on narrow ones, persists through the existing settings repository, and maps onto the already-implemented runtime modes (`ask_every_time`, `ask_destructive`, `never_ask`) without weakening any safety check.

### 3. Why It Changed
- The assistant header duplicated the sheet handle and the navigation, the dashboard summary only showed counts instead of something actionable, Settings needed a way to find a setting quickly, and the three permission cards repeated one choice three times.

### 4. Files Affected
- Modified: `lib/core/constants/app_strings.dart`, `lib/features/chat/controllers/chat_controller.dart`, `lib/features/home/pages/home_page.dart`, `lib/features/settings/pages/settings_page.dart`, `lib/features/shell/pages/app_shell.dart`, `lib/features/shell/widgets/assistant_overlay.dart`, `lib/features/shell/widgets/draggable_chat_sheet.dart`, `lib/shared/widgets/section_header.dart`, `lib/features/history/pages/task_detail_page.dart` (the "raw prompts" note now wraps instead of overflowing on narrow screens)
- Added: `lib/features/home/providers/today_focus_provider.dart`, `lib/features/home/widgets/today_focus_section.dart`, `lib/features/settings/models/permission_preset.dart`, `lib/features/settings/pages/about_page.dart`, `lib/features/settings/widgets/{settings_section,settings_row,settings_search_field,theme_mode_setting,text_size_setting,permission_preset_setting}.dart`
- Removed: `test/features/home/workspace_overview_test.dart` (the overview it covered no longer exists)
- Tests: `test/features/home/today_focus_test.dart`, `test/features/settings/settings_page_test.dart`, `test/features/settings/permission_preset_test.dart`, `test/features/shell/assistant_session_test.dart`, `test/features/chat/chat_controller_test.dart`, `test/widget_test.dart`
- This branch also reverts the previously pushed `1f363ce` working tree and re-implements the three areas above.

### 5. Testing
- `flutter analyze` → no errors or warnings; one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287` (file not touched by this change).
- `flutter test -j 1` → 349 tests passed.
- New assertions cover: no chat header, handle, or Close/New chat actions in the assistant panel; a fresh conversation after closing and reopening while Recent Chats still opens saved conversations; no reset on rebuilds, layout change, or a bounced drag; the busy-run guard in `ChatController`; Today's Focus showing real failed and interrupted tasks, excluding completed ones, opening task details, hiding the old overview, fitting a 320 dp screen, and an honest empty state; settings search filtering across sections with clear and empty states; the About page content; absence of card surfaces; the three-preset dropdown persisting `never_ask`; and the settings layout wrapping without overflow at 320 dp.

## [1.3.0-dev.8] - Restored Navigation Item Interaction Feedback

### 1. Date
2026-12-13

### 2. What Changed
- Restored the icon-level interaction feedback on navigation items that `1.3.0-dev.7` removed by mistake: `NavigationDestinationButton` again wraps the glyph in `AnimatedScale` on `AppMotion.fast`, compressing to `0.9` while pressed and lifting to `1.05` while hovered.
- Kept the outline/filled switch free of any animation. The interaction scale is driven only by hover and press and rests at `1` for both selected and unselected destinations, so changing destination never resizes, fades, or morphs a glyph. `AppRoundedIcon` still applies the rounded `FILL` axis and color directly with no `AnimatedDefaultTextStyle`.
- Added press feedback for unselected items: their background now steps from the hover tint (`0.06`) to a pressed tint (`0.1`) alpha, so pressing an inactive destination responds before the tap completes. Selected items keep `0.12` at rest and `0.18` while pressed.
- Restored the smooth background pill transition, hover tint, focus border, ink splash, and selection transition through the unchanged `AnimatedContainer` and `InkWell` feedback.
- No layout, spacing, or geometry changes: the full-width active pill, the single `AppSpacing.sm` navbar padding, equal destination widths, the assistant position, and the custom rail are all untouched.

### 3. Why It Changed
- The previous change removed every icon animation, but only the outline-to-filled icon transition was meant to become instant. Hover, press, focus, and selection feedback on the navigation item are separate from the glyph state and should stay smooth.

### 4. Files Affected
- Modified: `lib/features/shell/widgets/navigation_destination_button.dart`
- Tests: `test/features/shell/navigation_visuals_test.dart` (hover lift, press compression, press tint, selection via press, rest scale of `1` for both states)

### 5. Testing
- `flutter analyze` → no errors or warnings; one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287` (file not touched by this change).
- `flutter test -j 1` → 330 tests passed.
- New assertions cover: the icon resting at scale `1` before and after a destination change (no selection-driven scaling), the icon still growing above `1` on hover, compressing below `1` on press, the background changing between rest, hover, and pressed tints, and the filled/outline switch still happening on the first frame after a tap.
- Visually checked with the real `MaterialSymbolsRounded` font in temporary golden captures at 420×900 (hover on Planner, Finances selected at 2x pixel density) and 1160×820 dark (Planner selected on the rail): hover tint and lift visible, selected pill still full width with the 8 px gap from both bar ends, assistant unchanged, rail unchanged. Temporary captures were removed afterwards.

## [1.3.0-dev.7] - Static Navigation Icons and Navbar Edge Spacing

### 1. Date
2026-12-13

### 2. What Changed
- Removed every animation applied to the navigation icons. `AppRoundedIcon` now applies the rounded `FILL` axis and its color directly instead of through `AnimatedDefaultTextStyle`, and `NavigationDestinationButton` no longer wraps the icon in `AnimatedScale`. Active icons switch to filled on the next frame and inactive icons switch back to outline immediately, with no morph, fade, scale, or size tween.
- Kept the active background transition: the selection pill is still an `AnimatedContainer` on `AppMotion.fast` that shortens to zero with reduced motion.
- Added one parent horizontal padding (`AppSpacing.sm`) inside the floating navigation bar, so the active pill keeps an 8 px gap from the bar's rounded left and right ends. The padding wraps the whole destination row, so destination widths stay equal (76 px at 420 dp), the pill still fills its own item, item spacing stays even, and the assistant keeps its 8 px clearance on both sides.
- The wide-layout rail is untouched apart from the shared icon change (its own spacing already keeps the pill clear of the rail edges).
- Added a `navigation-bar` key to the bar container for geometry assertions.

### 3. Why It Changed
- Destination changes should read as an instant state swap in the icons while the background carries the motion, and the active pill sat too close to the navbar's rounded ends.

### 4. Files Affected
- Modified: `lib/shared/widgets/app_rounded_icon.dart`, `lib/features/shell/widgets/navigation_destination_button.dart`, `lib/features/shell/widgets/floating_navigation_bar.dart`
- Tests: `test/features/shell/navigation_visuals_test.dart` (balanced outer spacing, no icon animation, instant fill switch, background duration)

### 5. Testing
- `flutter analyze` → no errors or warnings; one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287` (file not touched by this change).
- `flutter test -j 1` → 329 tests passed.
- New assertions cover: equal 8 px left/right outer spacing that does not move when switching destination, no `AnimatedScale` or `AnimatedDefaultTextStyle` in the icon subtree, the background keeping a non-zero duration, and the filled state being present on the first frame after a tap.
- Visually checked with the real `MaterialSymbolsRounded` font in temporary golden captures at 360×780 (Home selected), 420×900 (Finances selected), and 1160×820 dark (Planner selected): the pill keeps visible space from both bar ends, fills its item, and the rail is unchanged. Temporary captures were removed afterwards.

## [1.3.0-dev.6] - Filled Navigation Icons and Full-Width Active Indicator

### 1. Date
2026-12-13

### 2. What Changed
- Navigation now has two icon states from a single glyph: inactive destinations render the outline Material Symbols Rounded icon, and the active destination renders the same glyph filled. The installed package (`material_symbols_icons` 4.2960.0) only ships 23 static `*_filled_rounded` constants; `calendar_month`, `folder`, and `account_balance_wallet` have none, so the shared `AppRoundedIcon` fills the outline code point through the rounded variable font's `FILL` axis (0 → 1). Icons stay defined exactly once, in `ShellDestination.icon`.
- Added the shared `NavigationDestinationButton`, used by both the bottom bar and the rail. The active background now spans the entire destination (80×48 in a 420 dp bottom bar, 72×56 in the 80 dp rail), keeps fully rounded corners, keeps equal destination widths, never overlaps a neighbour, and keeps 8 px clearance around the assistant action.
- Transitions use the existing motion tokens: the background animates, the icon fill and color animate through `AnimatedDefaultTextStyle`, and the icon scales subtly (idle 0.96, selected 1, hover 1.05, press 0.9). All durations collapse under `MediaQuery.disableAnimationsOf(context)`.
- The bottom bar paints its outline above the items so a full-width pill reaching the bar edge no longer covers the border.
- Rebuilt the wide-layout rail from `NavigationRail` into a `Column` of the shared destination buttons: Material's rail indicator has a fixed 56 px width and cannot fill the destination, which was the remaining gap. Rail behavior (tap to switch, tooltips, semantics, assistant at the top, divider) is unchanged.
- Added `AppSizes.navigationBarItemHeight`, `AppSizes.navigationRailWidth`, and `AppSizes.navigationRailItemHeight`; documented `ShellDestination` as the one place to swap destination icons.

### 3. Why It Changed
- Navigation needed a clearer active state: a filled icon inside an active background that reads as the whole selected tab, not a small badge around the glyph, and a smooth transition between the two states instead of a hard swap.

### 4. Files Affected
- Added: `lib/shared/widgets/app_rounded_icon.dart`, `lib/features/shell/widgets/navigation_destination_button.dart`
- Modified: `lib/features/shell/models/shell_destination.dart`, `lib/features/shell/widgets/floating_navigation_bar.dart`, `lib/features/shell/widgets/app_navigation_rail.dart`, `lib/core/theme/app_tokens.dart`
- Tests: added `test/features/shell/navigation_visuals_test.dart`; updated `test/features/shell/app_shell_test.dart` to assert `AppNavigationRail` instead of the replaced `NavigationRail`.

### 5. Testing
- `flutter analyze` → no errors or warnings; one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287` (file not touched by this change).
- `flutter test -j 1` → 327 tests passed.
- New navigation tests cover: active icon filled / inactive outlined, all destination icons from `MaterialSymbolsRounded`, equal destination widths, indicator width and height equal to the destination in both layouts, fully rounded corners, no overlap with the next destination, rail selection switching, and the indicator color in dark mode.
- Visually verified with the real `MaterialSymbolsRounded` font loaded in a temporary golden capture (420×900 compact light, 1100×900 wide dark): filled active glyphs, full-width pills, and unchanged page layouts. The temporary capture test and images were removed afterwards.

## [1.3.0-dev.5] - Interaction Polish and Workspace Overview

### 1. Date
2026-12-13

### 2. What Changed
- Removed the redundant assistant entry card from Home. The global assistant action in the navigation remains the single entry point; Recent chats, the AI runtime tile, and Recent tasks are unchanged.
- Added a compact Workspace overview to Home, built only from data the dashboard already reads: the `conversationListProvider` stream (total chats) and the `terminalTasksProvider` stream (finished tasks and the latest activity timestamp). While those streams are loading the tiles show an em dash, and an empty workspace shows `0`/`—` rather than invented activity. The overview stacks vertically below 340 px and turns into three columns otherwise.
- Extended the shared `AppSurface` interaction system instead of duplicating behaviour per widget: interactive surfaces now lift with a soft shadow and a faint primary tint on pointer hover, draw a primary focus ring for keyboard users, compress slightly while pressed (ripple kept), and keep pointer cursors. Non-interactive surfaces stay completely static. All durations use `AppMotion.fast` and collapse to zero when `MediaQuery.disableAnimationsOf(context)` is set.
- Added matching hover, focus, and press feedback to the floating navigation bar (hover background, selected tint, icon scaling, press compression, keyboard focus ring, rounded ripple) and to the wide-layout navigation rail (distinct `selectedIcon` size for a clearer selection).
- Reworked the assistant trigger into a stateful action with hover glow/scaling, focus ring, and press compression.
- Added primary hover and focus tints to the Settings theme, row, and permission `InkWell`s so all tappable rows respond consistently.
- Removed the remaining haptic calls from navigation and the assistant trigger; interaction feedback is now purely visual.
- Audited icons: every `Symbols.*` reference in `lib/` is a `_rounded` Material Symbols variant, and no other icon family is used.

### 3. Why It Changed
- The dashboard repeated the assistant action that already lives in the navigation, and it under-used the real local data that was already loaded. The interface also lacked pointer, keyboard, and press feedback outside touches, which made desktop and keyboard use feel flat.

### 4. Files Affected
- Modified: `lib/features/home/pages/home_page.dart`, `lib/core/constants/app_strings.dart`, `lib/core/theme/app_tokens.dart`
- Modified: `lib/shared/widgets/app_surface.dart`, `lib/features/shell/widgets/floating_navigation_bar.dart`, `lib/features/shell/widgets/app_navigation_rail.dart`, `lib/features/shell/widgets/assistant_trigger.dart`
- Modified: `lib/features/settings/pages/settings_page.dart`
- Modified: `test/widget_test.dart`, `test/features/agent/agent_ui_widgets_test.dart`
- Added: `test/features/home/workspace_overview_test.dart`, `test/shared/app_surface_interaction_test.dart`

### 5. Testing
- `dart format lib test` → 165 files formatted.
- `flutter analyze` → no errors or warnings; one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287` (file not touched by this change).
- `flutter test -j 1` → 322 tests passed.
- New tests cover: real conversation/finished-task counts and relative activity, the `0`/`—` empty state, the narrow stacked layout, removal of the assistant entry card, hover lift, press compression, keyboard focus ring, quiet non-interactive surfaces, and reduced-motion durations.

## [1.3.0-dev.4] - Frontend Visual Redesign (Soft Focus)

### 1. Date
2026-12-12

### 2. What Changed
- Reimagined the whole frontend around a "Soft Focus" visual system: a near-white canvas with a faint lavender halo, generous corner radii, tonal layering instead of heavy borders, restrained elevation, and short, purposeful motion. The existing seed color (`0xFF6B4FA0`), the light palette overrides, the dark scheme, the System/Light/Dark theme modes, and the text-size preference are unchanged.
- Refreshed the shared design tokens (spacing, radii, motion, elevation, sizes) and the central theme (app bar, cards, buttons, inputs, dialogs, sheets, sliders, switches, navigation, typography, page transitions).
- Added reusable design primitives: `AppSurface` (tinted, tappable surface with press feedback), `AppReveal` (one-shot entrance animation that respects reduced motion), and `AppIconBadge`.
- Refined, without changing structure or behavior, the floating bottom navigation bar, the assistant trigger, and the wide-layout `NavigationRail`; the shell now has a custom brand header and a circular account action.
- Reworked the assistant into a toast-style panel that morphs directly out of the floating navigation bar: tapping the center assistant action expands the pill itself into the conversation, and closing collapses it back into the bar. It opens at 75% height, expands to near-full height when dragged up, and collapses/dismisses when dragged down. The `assistant-sheet-handle` key, the tap-outside dismissal, and the close action are preserved.
- Redesigned the assistant conversation surface: header, empty state with suggestion chips, message bubbles, composer, permission prompt, and error banner.
- Redesigned Home with an editorial greeting, a single assistant entry surface, horizontal recent-chat cards, an AI runtime tile, recent task cards, and a quiet footer.
- Replaced the Planner, Library, and Finances placeholder pages with a shared `FutureDestinationView` that introduces each destination honestly without fabricated data.
- Redesigned Settings (appearance, tools, permissions, about), Task History and Task Detail, the AI Runtime Test screen, the understanding review card, the task progress timeline, the chat activity card, and the agent task start dialog.
- Preserved all existing backend logic, database access, providers, controllers, agent and permission behavior, routes, and user-facing strings that tests depend on.

### 3. Why It Changed
- Modernize the product's visual and interaction language while keeping the established palette, navigation model, accessibility behavior, and local-first architecture intact.

### 4. Files Affected
- Modified: `lib/core/theme/app_theme.dart`, `lib/core/theme/app_tokens.dart`
- Modified: `lib/features/shell/pages/app_shell.dart`, `lib/features/shell/widgets/app_navigation_rail.dart`, `lib/features/shell/widgets/assistant_composer.dart`, `lib/features/shell/widgets/assistant_overlay.dart`, `lib/features/shell/widgets/assistant_trigger.dart`, `lib/features/shell/widgets/draggable_chat_sheet.dart`, `lib/features/shell/widgets/floating_navigation_bar.dart`
- Modified: `lib/features/home/pages/home_page.dart`, `lib/features/planner/pages/planner_page.dart`, `lib/features/library/pages/library_page.dart`, `lib/features/finances/pages/finances_page.dart`
- Modified: `lib/features/settings/pages/settings_page.dart`, `lib/features/history/pages/task_detail_page.dart`, `lib/features/history/pages/task_history_page.dart`, `lib/features/history/widgets/task_history_tile.dart`, `lib/features/testing/pages/ai_runtime_test_page.dart`
- Modified: `lib/features/chat/widgets/agent_task_start_dialog.dart`, `lib/features/chat/widgets/chat_activity_card.dart`, `lib/features/chat/widgets/chat_message_bubble.dart`, `lib/features/agent/widgets/task_progress_timeline.dart`, `lib/features/agent/widgets/understanding_review_card.dart`
- Modified: `lib/shared/widgets/empty_state.dart`, `lib/shared/widgets/section_header.dart`, `lib/shared/widgets/status_chip.dart`
- Added: `lib/features/shell/widgets/future_destination_view.dart`, `lib/shared/widgets/app_surface.dart`, `lib/shared/widgets/app_reveal.dart`, `lib/shared/widgets/app_icon_badge.dart`

### 5. Testing
- `dart format lib test` → all 163 files formatted.
- `flutter analyze` → no errors or warnings; one pre-existing info-level `prefer_initializing_formals` in `lib/core/conversations/conversation_manager.dart:287` (file not touched by this change).
- `flutter test -j 1` → 314 tests passed.
- Known limitation: the default parallel `flutter test` run intermittently fails the timing-sensitive test `test/core/ai/agent/agent_runner_test.dart: preserves stepsUsed when cancelled on a later execution step` under load. It passes in isolation and in serial runs; the agent runner was not modified by this change.
- Temporary widget-test screenshots were captured at 420×900 (light Home, assistant, Settings) and 1150×820 (dark Home) to review layout; the temporary capture test was removed afterwards.

## [1.3.0-dev.3] - Main Application Shell and Documentation Reconciliation

### 1. Date
2026-12-09

### 2. What Changed
- Merged PR #10: added a responsive application shell with phone bottom navigation and a tablet `NavigationRail`, a center Assistant action, a redesigned Home dashboard, and a Settings screen for System, Light, and Dark themes and a persistent text-size preference. Existing Agent and History pages remain available as full-screen routes, and C3 behavior is unchanged.
- Follow-up improvements from the shell review: platform non-linear text scaling is preserved and the user text-size multiplier is applied on top; text-size changes preview live while persistence now occurs when slider interaction ends; reusable design values were centralized; and the About description wording was corrected.
- Reconciled project documentation after PR #10: updated `README.md` implementation status and architecture tree, and added pull request review and approval rules to `AGENTS.md`.
- Recorded a documentation-history clarification for PR #9: its changes included both `README.md` and `AGENTS.md` (branch synchronization rules), although the earlier changelog entry listed only `README.md`. The earlier entry is preserved unchanged.

### 3. Why It Changed
- Bring README implementation claims and project rules in line with the merged application shell, dashboard, and settings work.
- Clarify PR review and approval expectations, and preserve an accurate record of the PR #9 documentation follow-up without rewriting historical entries.

### 4. Files Affected
- Modified: `README.md`, `AGENTS.md`, `CHANGELOG.md`

### 5. Testing
- As reported in the merged PR #10 description: 308 tests passed before the final wording-only change; 16 focused settings, shell, and widget tests passed after that change; `flutter analyze` reported no issues; and `git diff --check` was clean.
- This documentation-only change: `git diff --check` → clean. No application tests were run for this task.

## [1.3.0-dev.2] - README Documentation Correction

### 1. Date
2026-12-09

### 2. What Changed
- Corrected the "Current development phase" header in `README.md` to list Phases A, B, C1, C2, and C3 as merged into `main`.
- Updated the implementation status line to reflect that C3 is implemented on `main`.

### 3. Why It Changed
- Ensure the README accurately represents the current implementation state per the live Git base.
- Follow-up documentation correction after PR #8 reconciled `AI_RUNTIME_DESIGN.md`.

### 4. Files Affected
- Modified: `README.md`

### 5. Testing
- `git diff --check` → clean.
- Reviewed README phase status for accuracy against `origin/main`.
- No application source code or database schema changes.

## [1.3.0-dev.1] - Team Instructions & Role-Based Agent Rules

### 1. Date
2026-12-08

### 2. What Changed
- Established three private role-based global instruction files outside the repository (project lead & AI systems; UI & experience; data & platform) that share identical general development rules and differ only in role-specific scope and restrictions.
- Expanded the shared root `AGENTS.md` with team ownership, development versioning (`MAJOR.MINOR.PATCH-dev.NUMBER`), mandatory append-only changelog rules, the PR-based changelog workflow, and documentation ownership/conflict-prevention rules.
- Updated `README.md` versioning and Git contribution guidance to match the new development versioning and PR changelog workflow.
- Confirmed no active `HANDOFF.md` references remain; historical changelog content was preserved unchanged.

### 3. Why It Changed
- Establish a clear two-level instruction system: private global role rules for each contributor and one shared project rule set for LatentSpace.
- Prevent overlapping edits to shared documentation and accidental rewriting of changelog history.

### 4. Files Affected
- Modified: `AGENTS.md`, `CHANGELOG.md`, `README.md`
- External only (not committed): `AGENTS.project-lead.md`, `AGENTS.ui-experience.md`, `AGENTS.data-platform.md`

### 5. Testing
- Documentation-only change. `git diff --check` → clean. Verified the three global files share byte-identical general rules and differ only in role-specific sections. No application tests run.

## [Unreleased] - Documentation

### 1. Date
2026-12-08

### 2. What Changed
- Removed `HANDOFF.md` and every workflow instruction that required reading, updating, or maintaining it. Continuity now relies on `AGENTS.md`, `CHANGELOG.md`, the architecture docs, and live Git state.
- Added a mandatory append-only rule for `CHANGELOG.md` to the root `AGENTS.md`: new entries are added at the top and previous entries are never rewritten, replaced, reorganized, or removed.

### 3. Why It Changed
- Maintaining a separate handoff report consumed unnecessary development and AI time; the repository, changelog, architecture docs, and Git history already provide continuity.
- Prevent accidental loss or rewriting of historical changelog records.

### 4. Files Affected
- Deleted: `HANDOFF.md`
- Modified: `AGENTS.md`, `CHANGELOG.md`

### 5. Testing
- Documentation-only change. `git diff --check` → clean. No application tests run.

## [Unreleased] - Phase C (C3)

### 1. Date
2026-12-07

### 2. What Changed
- **Phase C — User Approval Interface (C3):**
  - Added an idempotent `AgentWorkspaceBootstrap` that provisions an app-private **development workspace** (temporary-directory filesystem plus snapshot storage) and registers a `workspaces` row via the new `WorkspaceRepository.findByRootUri`; exposed through `agentWorkspaceBaseDirectoryProvider` and `agentWorkspaceProvider`. Android SAF remains out of scope.
  - Added `AgentTaskSession` (`NotifierProvider`, non-auto-disposed) and immutable `AgentTaskSessionState` bridging `AgentRunner` callbacks to UI state: submit, understanding approve/correct, tool selection limited to `allowedTools`, permission grants, cancellation, and live subscription to persisted task status, events, and tool calls.
  - Added a backward-compatible optional `onTaskCreated(taskId)` callback to `AgentRunner.runTask` (fires after task persistence, before understanding confirmation) so the controller can subscribe immediately; execution and permission flow are unchanged.
  - Added the agent UI: request input, understanding review card (explicit approval, correction validation, tool-scope checkboxes), blocking tool-permission dialog (hides “allow for task” for `sensitive`/`external`), real progress timeline, status section, and cancel control.
  - Added task history: terminal task list, detail view (metadata, persisted events, tool risk/approval/timing, final answer only), and empty state; raw prompts, tool arguments, and intermediate results are not displayed.
  - Moved `StatusChip` to `lib/shared/widgets/` and added shared status/risk/approval label-color helpers; added Home navigation to Agent Task and History.
  - Safety preserved: no auto-approval, `ToolPermissionPolicy` remains the authority, `sensitive`/`external` tools always prompt per call, and no token streams or model reasoning are persisted.
  - Applied the C3 review fixes: terminal `AgentRunResult.status` now sets `taskStatus`; terminal results resolve/clear pending understanding and permission completers without approving; task/event/tool-call subscriptions are cancelled on terminal completion (late responses cannot mutate a finished task); history providers are auto-disposed; the session provider stays non-auto-disposed so navigation never cancels a run; and concurrent workspace provisioning converts the `rootUri` unique-constraint race into `WorkspaceAlreadyExistsException` and reuses the existing workspace.
  - Applied the F3 fix: all three task-progress callbacks now verify the incoming task identity against the current session, so a stale callback from a previous task cannot overwrite the new task's status, events, or tool calls.
  - Applied the history privacy fix: history list and detail views show a neutral `Agent Task` label when a task has no title and never fall back to the raw user request.

### 3. Why It Changed
- Give users explicit control over the agent: review understanding, choose tool scope, approve or deny individual tool calls, watch only real persisted progress, and review finished tasks.
- Close the low-severity review findings (F2–F8) without weakening cancellation, permissions, or navigation-survival behavior.

### 4. Files Affected
- Added: `lib/core/services/agent_workspace.dart`, `lib/core/services/agent_workspace_bootstrap.dart`, `lib/core/services/agent_workspace_providers.dart`, `lib/shared/agent_status_display.dart`, `lib/shared/widgets/status_chip.dart`, `lib/features/agent/models/agent_task_session_state.dart`, `lib/features/agent/controllers/agent_task_session.dart`, `lib/features/agent/pages/agent_task_page.dart`, `lib/features/agent/widgets/understanding_review_card.dart`, `lib/features/agent/widgets/tool_permission_dialog.dart`, `lib/features/agent/widgets/task_progress_timeline.dart`, `lib/features/agent/widgets/task_progress_section.dart`, `lib/features/history/providers/history_providers.dart`, `lib/features/history/pages/task_history_page.dart`, `lib/features/history/pages/task_detail_page.dart`, `lib/features/history/widgets/task_history_tile.dart`, `test/features/agent/agent_task_session_test.dart`, `test/features/agent/agent_ui_widgets_test.dart`, `test/features/history/task_history_pages_test.dart`, `test/core/services/agent_workspace_bootstrap_test.dart`
- Modified: `lib/core/ai/agent/agent_runner.dart`, `lib/core/database/repositories/workspace_repository.dart`, `lib/features/testing/pages/ai_runtime_test_page.dart`, `lib/features/home/pages/home_page.dart`, `test/core/ai/agent/agent_runner_test.dart`, `test/core/database/workspace_repository_test.dart`, `AGENTS.md`, `CHANGELOG.md`
- Deleted: `lib/features/testing/widgets/status_chip.dart` (moved to shared)

### 5. Testing
- `flutter analyze` → No issues found.
- `flutter test` → 284/284 passed, 0 failed (added a deterministic stale-update regression test covering task status, events, and tool calls, including that legitimate updates for the current task are still applied; added history privacy tests confirming titled tasks show their title, untitled or whitespace-only tasks show `Agent Task`, and the raw user request is never displayed).
- Confirmed the regression test fails when the task-identity guards are removed.
- `git diff --check` → clean.

## [Unreleased] - Phase C (C2)

### 1. Date
2026-12-07

### 2. What Changed
- **Phase C — Tool Execution & Permission Integration (C2):**
  - Extended `UnderstandingProposal` and `AgentResponseParser.parseUnderstanding()` with optional structured `allowed_tools` task-scope proposals (with validation and deduplication), and updated `AgentPromptBuilder` to request `allowed_tools` in understanding prompts and surface only user-granted tools (`grantedTools`) in execution prompts.
  - Added optional `grantedTools` to `UnderstandingDecision.approve(...)` so the caller/future UI must explicitly select and approve destructive-tool scope; `grantedTools == null` or empty grants no destructive-tool permissions, and any tool outside the model-proposed `allowed_tools` list is excluded.
  - Added `ToolPermissionGrant` (`allowOnce`, `allowForTask`, `deny`) and `ToolPermissionDecisionHandler` (`onPermissionDecision` on `AgentRunner.runTask`) while preserving backwards-compatible `ToolPermissionHandler` (`onPermissionRequest`).
  - Updated `ToolPermissionPolicy` and `ToolExecutor` to evaluate `toolName` against structured `scopedAutoApproveTools` (autonomous mode) and `taskApprovedTools` (per-task cached approvals), enforcing inside `ToolPermissionPolicy.evaluate()` that `sensitive` and `external` tools always require explicit per-call user approval regardless of `autoApproveRiskLevels`, `scopedAutoApproveRiskLevels`, or `taskApprovedTools`.
  - Replaced the temporary C1 `_policyForMode` stub in `AgentRunner` with user-confirmed task-scope + per-task approval caching and durable `permissionResolved` event descriptions.
  - Added 10 unit/integration tests covering `allowed_tools` parsing, `grantedTools == null` / empty / unproposed-tool rejection, policy-level `sensitive`/`external` enforcement, scoped autonomous vs `require_permission` policy evaluation, cross-task isolation, denied-execution safety, `allowForTask` caching for `destructive` vs per-call enforcement for `sensitive`/`external` tools, and callback validation (`241/241` total tests passing).

### 3. Why It Changed
- Ensure model-proposed `allowed_tools` never self-grant destructive-tool permissions when understanding is approved, enforce explicit user selection within proposed bounds in `autonomous` mode, and support per-task approval caching and durable permission audit records without weakening `sensitive`/`external` safety boundaries.

### 4. Files Affected
- Modified: `lib/core/ai/agent/agent_response.dart`, `lib/core/ai/agent/agent_prompt_builder.dart`, `lib/core/ai/agent/agent_runner_models.dart`, `lib/core/ai/agent/tools/tool_permissions.dart`, `lib/core/ai/agent/tools/tool_executor.dart`, `lib/core/ai/agent/agent_runner.dart`, `test/core/ai/agent/agent_response_test.dart`, `test/core/ai/agent/tools/tool_executor_test.dart`, `test/core/ai/agent/agent_runner_test.dart`, `CHANGELOG.md`, `HANDOFF.md`

### 5. Testing
- `flutter analyze` → No issues found.
- `flutter test` → 241/241 passed, 0 failed.

## [Unreleased] - Phase C (C1)

### 1. Date
2026-12-07

### 2. What Changed
- **Phase C — Agent Loop (C1):**
  - Added `TaskPermissionMode` (`autonomous`, `require_permission`, default `require_permission`) and typed `SettingsRepository.getTaskPermissionMode()` / `setTaskPermissionMode()` helpers.
  - Added `AgentResponseParser`, `UnderstandingProposal`, and `AgentModelResponse` (`ToolCallResponse`, `FinalAnswerResponse`) for structured JSON model outputs.
  - Added `AgentPromptBuilder` to construct understanding-confirmation and bounded-execution prompts (stripping non-standard `requiredByOperation` keys from tool schemas).
  - Added `AgentRunner` and supporting models (`UnderstandingDecision`, `ToolPermissionRequest`, `AgentRunResult`, `AgentRunnerBusyException`) connecting `InferenceEngine`, `ToolRegistry`, `ToolExecutor`, `AgentTaskRepository`, `AgentEventRepository`, `AgentToolCallDao`, and `SettingsRepository`.
  - Enforced mandatory understanding approval (with correction/cancellation loop and bounded parse-error retries), bounded execution (`maxSteps`), synchronous single-active-task guard, immediate callback-unblocking cancellation (with clean tool-call/permission-event closure), accurate `stepsUsed` reporting, and real milestone/tool-call persistence (without persisting per-token streams or private reasoning).
  - Updated `InferenceChannelHandler` to recreate its LiteRT `Conversation` after each generation turn so `generate(prompt)` remains stateless across steps and tasks without changing `InferenceEngine`.
  - Temporary C1 safety policy: until structured, enforceable task-scope grants exist, both `require_permission` and `autonomous` modes keep `destructive`, `sensitive`, and `external` tools behind explicit user approval (auto-approving only `safe` tools).
  - Wired `inferenceEngineProvider`, `toolRegistryProvider`, and `agentRunnerProvider` in `lib/core/services/service_providers.dart`.
  - Added 38 unit tests in `test/core/ai/agent/` using a scripted mock `InferenceEngine`.
  - Report a cancellation that surfaces from the inference stream as an `InferenceEngineException` as `cancelled` instead of `failed`, while genuine generation errors still fail; regression test injects the error after `cancelActiveTask()`.
  - Re-check cancellation after each tool finishes so cancelling while the final allowed tool runs reports `cancelled` instead of the `maxSteps` failure; an already-running tool still finishes and its records complete.
  - Unexpected `onPermissionRequest` errors now finalize the permission and tool-call records as denied/failed (never `pending`) and fail the task, keeping them distinct from user cancellation.
  - Fixed final-answer cancellation, event-persistence, and terminal-event concurrency races (Race A, Race B, and E1): `AgentTaskDao.updateStatus` / `AgentTaskRepository.markCompleted` now save `status`, `resultPayload`, and `completedAt` in a single atomic SQLite `UPDATE`; `onlyIfActive` opt-in support is available across `AgentTaskRepository` status methods (`false` by default to preserve Phase A); `AgentRunner` inspects the actual committed DB state when a conditional update affects zero rows so SQLite decides the single terminal winner; `AgentEventRepository.appendIfAbsent` performs the existence check, sequence assignment, and insert inside a single `_dao.transaction(...)`; and a `TASK_COMPLETED` event persistence failure preserves the committed `completed` task while rethrowing the error honestly (cross-repository task+event commit remains non-transactional as a documented limitation). Added 7 final-answer race/terminal-state tests in `agent_runner_test.dart` and 2 atomic `appendIfAbsent` tests in `agent_event_repository_test.dart`.
  - Fixed M1 and M2 review findings: `RecoveryService.recoverInterruptedTasks` now updates status conditionally (`onlyIfStatusIn: AgentTaskStatus.active`) inside its transaction so a task completed during recovery is never overwritten or logged as `TASK_INTERRUPTED` (+1 regression test in `recovery_service_test.dart`); `AgentRunner._failTask` inspects persisted DB state when `markFailed(..., onlyIfActive: true)` affects zero rows and returns an `AgentRunResult` matching the actual committed terminal state (+3 regression tests in `agent_runner_test.dart`).

### 3. Why It Changed
- Implement the central C1 agent runner connecting local inference, understanding confirmation, permission modes, and sandboxed filesystem tools while keeping inference, UI, and persistence cleanly separated.

### 4. Files Affected
- Modified:
  - `android/app/src/main/kotlin/com/example/latentspace/InferenceChannelHandler.kt`
  - `lib/core/ai/agent/agent_status.dart`
  - `lib/core/database/daos/agent_task_dao.dart`
  - `lib/core/database/repositories/agent_event_repository.dart`
  - `lib/core/database/repositories/agent_task_repository.dart`
  - `lib/core/database/repositories/settings_repository.dart`
  - `lib/core/services/recovery_service.dart`
  - `lib/core/services/service_providers.dart`
  - `test/core/database/agent_event_repository_test.dart`
  - `test/core/services/recovery_service_test.dart`
  - `CHANGELOG.md`
- Created:
  - `lib/core/ai/agent/agent_response.dart`
  - `lib/core/ai/agent/agent_prompt_builder.dart`
  - `lib/core/ai/agent/agent_runner_models.dart`
  - `lib/core/ai/agent/agent_runner.dart`
  - `test/core/ai/agent/agent_response_test.dart`
  - `test/core/ai/agent/agent_runner_test.dart`

### 5. Testing
- `flutter analyze`: No issues found.
- `flutter test`: 231/231 tests passed (187 pre-C1 + 41 C1 agent tests + 2 `AgentEventRepository.appendIfAbsent` tests + 1 `RecoveryService` conditional-update regression test).
- Not verified: Android native `InferenceChannelHandler` Kotlin behavior on a physical device or emulator.

---

## [1.2.0+19] - 2026-12-03

### 1. Date
2026-12-03

### 2. What Changed
- **Phase B — Filesystem Tool Layer:**
  - Added a backend-independent `SandboxFileSystem` contract over workspace-relative paths, plus `FileSystemEntry` metadata.
  - Added `WorkspacePath` normalization that rejects absolute paths, parent traversal, backslashes, and null bytes.
  - Added `TempDirectoryFileSystem` for development and tests. It verifies symlinks against the canonical workspace root, detects symlinks without following them, and lists them only when explicitly requested.
  - Added `SnapshotStorage` + `DirectorySnapshotStorage` and `FileSnapshotService` with FNV-1a checksums, file/directory/symlink snapshots, single-snapshot rollback, and newest-first task rollback that continues after individual failures.
  - Added `FileSnapshotDao` and wired `fileSnapshotDaoProvider`; regenerated Drift code. Advanced the database schema to version `3` with migrations adding `file_snapshots.kind` (v2) and `file_snapshots.creation_order` (v3, populated by an `AFTER INSERT` SQLite trigger and backfilled for existing rows).
  - Added the tool framework: `AgentTool`, `ToolContext`, `ToolResult`, JSON-schema-subset argument validation, typed accessors, `ToolRegistry`, `ToolPermissionPolicy`, and `ToolExecutor`.
  - Added five filesystem tools: `read_file` and `search_files` (safe); `create_file`, `edit_file`, and `organize_files` (destructive). `organize_files` supports move, copy, rename, create_directory, and recursive delete.
  - Destructive tools snapshot affected files, directories, and symlinks before overwriting, editing, moving, renaming, or deleting.
  - Explicit denial blocks execution even for safe tools; safe tools otherwise run without prompting.
  - Preserved the existing inference runtime, native Kotlin handlers, and runtime test screen.
- **Phase B review hardening (symlink safety and snapshot integrity):**
  - `TempDirectoryFileSystem` resolves every path in two stages: the parent chain is always verified inside the canonical workspace root, and reads additionally require the final component's link target (if any) to stay inside. `writeBytes`, `writeText`, `createDirectory`, and `copy` now refuse a symbolic link at the final component instead of writing through to its target. `exists`, `stat`, `delete`, `readSymlink`, and `move` operate on the link itself, so broken and outside-pointing links can be inspected, moved, and deleted without touching their targets; `delete` on a link never removes the target. Symlink metadata is taken from the target only when it stays inside the workspace (size 0 / current time otherwise). `move` with overwrite deletes a link destination via `Link.delete()`, leaving the target untouched.
  - Destructive tools (`create_file`, `edit_file`, `organize_files` move/rename/copy) reject symbolic-link paths via `rejectSymlink` before `captureBeforeChange`, so refused mutations leave no stray snapshot rows; `delete` still removes links because cleanup and rollback depend on it.
  - `search_files` name mode matches file names (`entry.name`) instead of relative paths.
  - `FileSnapshotService` validates snapshot `kind` on capture (unknown kinds rejected) and on restore (unknown kind fails before any workspace mutation); rollback verifies the checksum before touching the workspace, clears conflicting entries (deletes a link without following it; refuses file-over-directory and directory-over-file restores), recreates missing parent directories so nested symlink trees restore correctly newest-first, and refuses to restore through a link. Checksums are now formatted as 16 unsigned lowercase hex digits — Dart's signed 64-bit ints previously produced negative, unpadded strings (`toUnsigned(64)` is a no-op for values ≥ 2^63).
  - `DirectorySnapshotStorage` validates that each locator resolves lexically and by ancestor-resolution walk inside the snapshot directory before reading or deleting (broken or escaping links rejected), and refuses to save through a planted symbolic link.
  - Database migration test added: schema `1` → `2` adds `file_snapshots.kind` on the system SQLite (including `DROP COLUMN` support) and legacy rows read back as `kind == 'file'`.
  - `FileSnapshotDao`: `getForTask` and `getUnrestoredForTask` order by `createdAt` and then `creation_order` (a dedicated integer column populated by a SQLite `AFTER INSERT` trigger) so snapshots with identical timestamps restore deterministically in true creation order regardless of random UUIDs or `VACUUM`.
  - Documentation & regression coverage: documented the Phase B listing statement (links are listed only when `includeSymlinks` is true), symlink rules, symlink-over-directory restoration (removes the directory without following links inside it), stable snapshot ordering, rollback limitations (newly created files/directories are not removed, so moving a file leaves the moved destination copy), and the `requiredByOperation` schema-stripping note (LOW-6 — prompt-integration note, no runtime code today) in `docs/architecture/PHASE_B_FILESYSTEM_TOOLS.md` and `README.md`. Added 3 regression tests in `test/core/filesystem/file_snapshot_service_test.dart`.
- **Versioning:** Advanced `pubspec.yaml` to `1.2.0+19` (new backwards-compatible capability; build number 19).
- **Documentation:** Updated `README.md` with the tool layer, safety rules, limits, and structure. Added `docs/architecture/PHASE_B_FILESYSTEM_TOOLS.md`.

### 3. Why It Changed
- Implement the approved Phase B scope: testable filesystem tools with strict workspace boundaries, snapshots/rollback, validation, and risk-based permissions, while keeping the implementation independent of Android SAF so a backend can be added later without rewriting tools or the agent engine.
- The post-implementation review (HIGH-1, MED-1..4, LOW-1..5, LOW-7) found a symlink write-through flaw that could corrupt link targets with a failed rollback, broken/outside links that could not be managed or deleted, a signed-checksum formatting bug, missing v1→v2 migration coverage, locator-escape gaps in snapshot storage, and a basename mismatch in name search. The hardening closes all of them without widening permissions, weakening path validation, or following links during mutations.

### 4. Files Affected
- Modified:
  - `pubspec.yaml`, `README.md`, `CHANGELOG.md`
  - `lib/core/database/app_database.dart` and `lib/core/database/app_database.g.dart`
  - `lib/core/database/database_providers.dart`
  - `lib/core/database/tables/file_snapshots_table.dart`
  - `lib/core/database/daos/file_snapshot_dao.dart` (stable `createdAt`, `creationOrder` ordering)
  - `lib/core/filesystem/temp_directory_file_system.dart`, `lib/core/filesystem/sandbox_file_system.dart`, `lib/core/filesystem/snapshot_storage.dart`, `lib/core/filesystem/file_snapshot_service.dart` (review hardening)
  - `lib/core/ai/agent/tools/filesystem_tool_support.dart` (`rejectSymlink`)
  - `lib/core/ai/agent/tools/filesystem/create_file_tool.dart`, `edit_file_tool.dart`, `organize_files_tool.dart`, `search_files_tool.dart` (symlink guards; basename matching)
  - `test/core/filesystem/` (extended), `test/core/ai/agent/tools/` (extended)
  - `docs/architecture/PHASE_B_FILESYSTEM_TOOLS.md` (symlink rules, snapshot/restore, and schema-stripping updates)
- Created:
  - `lib/core/database/daos/file_snapshot_dao.dart` (+ generated `.g.dart`)
  - `lib/core/filesystem/` — `file_system_entry.dart`, `workspace_path.dart`, `sandbox_file_system.dart`, `temp_directory_file_system.dart`, `snapshot_storage.dart`, `file_snapshot_service.dart`
  - `lib/core/ai/agent/tools/` — `agent_tool.dart`, `tool_arguments.dart`, `tool_exceptions.dart`, `tool_registry.dart`, `tool_permissions.dart`, `tool_executor.dart`, `filesystem_tool_support.dart`, `filesystem_tools.dart`
  - `lib/core/ai/agent/tools/filesystem/` — read, create, edit, organize, and search tools
  - `test/core/filesystem/` — path, temp backend, snapshot, snapshot storage, and locator-escape tests
  - `test/core/database/file_snapshot_migration_test.dart` (v1 → v2 schema migration regression test)
  - `test/core/ai/agent/tools/` — argument, permission/executor, and filesystem tool tests
  - `test/helpers/filesystem_tool_test_context.dart`
  - `docs/architecture/PHASE_B_FILESYSTEM_TOOLS.md`

### 5. Testing
- `flutter analyze`: No issues found.
- `flutter test`: 187/187 tests passed (baseline was 145; +42 regression tests covering the review findings: symlink resolution/guards, tool-level symlink refusal, nested-symlink and conflict restore, symlink-over-directory safety, kind validation, unsigned checksums, locator escapes, name-mode matching, v1 → v3 and v2 → v3 schema migrations, identical-timestamp creation-order snapshot rollback, `VACUUM` ordering stability, and rollback limitations).
- `flutter build apk --debug`: Succeeded. APK: `build/app/outputs/flutter-apk/app-debug.apk` (219076283 bytes, SHA-256 `9266f57febe49644f6dc85e3f0f032fcbb674e0379564f137365de547fe9d036`), copied to `/root/Downloads/LatentSpace-1.2.0-debug.apk`. Verified applicationId `com.example.latentspace`, version `1.2.0` (code `19`), minSdk `24`. The APK is byte-identical to the Phase B build because none of the Phase A/B libraries are reachable from `main()` yet (agent-loop integration is deferred to a later phase), so the compiled kernel is unchanged.
- Not verified: Android SAF backend (not implemented) and on-device behavior. No Android device or emulator is available, so no runtime claims are made.

---

## [1.1.0+18] - 2026-12-01

### 1. Date
2026-12-01

### 2. What Changed
- **Phase A — Persistence and Dependency Foundation:**
  - Added Drift (`drift` 2.35.x) with `package:sqlite3` 3.x native bindings. Avoided the end-of-life `sqlite3_flutter_libs`/`drift_flutter` shims by using `drift/native` with `path_provider` directly.
  - Added an agent-centric SQLite schema (schema version 1) in `lib/core/database/tables/`:
    - `workspaces`, `agent_tasks`, `agent_events`, `agent_tool_calls`, `task_artifacts`, `file_snapshots`, `local_models`, `app_settings`.
  - Enabled `PRAGMA foreign_keys = ON`, WAL journal mode, `synchronous = NORMAL`, and `busy_timeout = 5000`, with an explicit migration hook for future versions.
  - Added DAOs for workspaces, tasks, events, tool calls, models, and settings, plus Drift-generated companions.
  - Added repositories: `WorkspaceRepository`, `AgentTaskRepository`, `AgentEventRepository`, `ModelRepository`, and `SettingsRepository`.
  - Added Riverpod DI providers for the database, DAOs, and repositories, plus `RecoveryService` wiring.
  - Added `RecoveryService`, which marks orphaned `queued`/`running`/`waiting_permission` tasks as `interrupted` and appends a real `TASK_INTERRUPTED` event inside a transaction. It is not yet invoked from app startup.
  - Added `AgentTaskStatus`, `AgentValidationStatus`, `AgentEventStatus`, `AgentEventType`, `ToolRisk`, and `ApprovalState` constants.
  - Preserved the existing model import, LiteRT engine, native Kotlin handlers, and runtime test screen without modification.
- **Versioning:** Advanced `pubspec.yaml` to `1.1.0+18` (new backwards-compatible foundation capability; build number 18).
- **Documentation:** Updated `README.md` with the database foundation, dependencies, structure, and code-generation command. Added `docs/architecture/PHASE_A_FOUNDATION.md`.

### 3. Why It Changed
- Establish the persistent, agent-centric data foundation and dependency-injection layer required before implementing the agent loop, tools, chat, History, and background execution, without rewriting the working inference runtime.

### 4. Files Affected
- Modified:
  - `pubspec.yaml`, `pubspec.lock`
  - `README.md`, `CHANGELOG.md`
  - `linux/flutter/generated_plugins.cmake`, `windows/flutter/generated_plugins.cmake` (path_provider plugin registration)
- Created:
  - `lib/core/ai/agent/agent_status.dart`
  - `lib/core/database/app_database.dart` (+ `app_database.g.dart`)
  - `lib/core/database/database_providers.dart`
  - `lib/core/database/tables/` (8 table files)
  - `lib/core/database/daos/` (6 DAOs + generated `.g.dart` files)
  - `lib/core/database/repositories/` (5 repositories)
  - `lib/core/services/recovery_service.dart`, `lib/core/services/service_providers.dart`
  - `test/helpers/test_database.dart`
  - `test/core/database/` (workspace, settings, task, event, provider tests)
  - `test/core/services/recovery_service_test.dart`
  - `docs/architecture/PHASE_A_FOUNDATION.md`

### 5. Testing
- `flutter analyze`: No issues found.
- `flutter test`: 45/45 tests passed (20 existing runtime tests + 25 new database, repository, recovery, and provider tests).
- Not verified: Android APK build and on-device behavior. The environment's AAPT2 is routed through `droiddeck-fex` and fails to start (requires Steam Linux Runtime 3.0), and no Android device or emulator is available. No runtime claims are made.

---

## [1.0.16+17] - 2026-12-01

### 1. Date
2026-12-01

### 2. What Changed
- **Repository Hygiene and Version Synchronization (no application behavior change):**
  - Synchronized `pubspec.yaml` version from `1.0.0+1` to `1.0.16+17`, matching the latest documented release (`1.0.16`) and advancing the build number from `1` to `17`.
  - Updated `README.md`:
    - Corrected the framework version to Flutter `3.50.1`.
    - Replaced the stale project-structure tree with the actual `lib/`, Android native, and `test/` layout.
    - Added a "Current Implementation Status" section that clearly separates implemented runtime prototype components from planned agent/database/chat/history features.
    - Documented the Android platform channels and model storage location.
- No Dart or Kotlin application source was modified. The duplicate-model import logic was intentionally left unchanged pending runtime evidence.

### 3. Why It Changed
- The version in `pubspec.yaml` had drifted far behind `CHANGELOG.md`, and the README described an older structure that omitted the inference runtime and testing modules. Correcting both gives a truthful baseline before architecture implementation begins.

### 4. Files Affected
- Modified:
  - `pubspec.yaml`
  - `README.md`
  - `CHANGELOG.md`

### 5. Testing
- `flutter analyze` and `flutter test` were run after the documentation and version changes (see task report for results).
- Runtime verification of the model import/duplicate issue remains **unverified** because no Android device or emulator was available. The existing debug APK was built after the v1.0.9 deduplication fix but has not been exercised on hardware.

---

## [1.0.16] - 2026-11-27

### 1. Date
2026-11-27

### 2. What Changed
- **Private GitHub Repository Created and Pushed:**
  - Created private repository `Giedel/latentspace-app` at `https://github.com/Giedel/latentspace-app`.
  - Corrected Git author identity on all commits to `Giedel <g.escobido.538095@umindanao.edu.ph>`.
  - Committed the pending `.flutter-plugins` entry to `.gitignore`.
  - Configured `gh auth git-credential` as the local Git credential helper.
  - Pushed `main` to `origin/main` with tracking set.

### 3. Why It Changed
- Establish private remote version control for LatentSpace on GitHub under the authenticated account `Giedel`.

### 4. Files Affected
- `.gitignore` (new commit for `.flutter-plugins` entry)
- Local Git config (`credential.helper` set to `gh auth git-credential`)

### 5. Testing
- `flutter analyze`: No issues found (ran in 12.3s).
- `flutter test`: 20/20 tests passed.
- `git status`: Working tree clean, branch tracking `origin/main`.
- `gh repo view Giedel/latentspace-app`: Visibility confirmed `PRIVATE`.

---

## [1.0.15] - 2026-11-27

### 1. Date
2026-11-27

### 2. What Changed
- **Git Version Control Initialization & Ignore Configuration:**
  - Updated root `.gitignore` to exclude Flutter/Dart/Android build outputs, IDE files, `.env*` files, signing keys/keystores, AI model binaries (`*.litertlm`, `*.gguf`, `*.tflite`, `*.onnx`, `*.bin`), APK/AAB binaries, and local SQLite database files while preserving `pubspec.lock`, `CHANGELOG.md`, and `docs/`.
  - Updated `android/.gitignore` so Gradle wrapper files (`gradlew`, `gradlew.bat`, `gradle-wrapper.jar`) are properly tracked.
  - Documented Semantic Versioning (`MAJOR.MINOR.PATCH`) and the recommended Git commit workflow in `README.md`.
  - Initialized the local Git repository on the `main` branch with initial commit `chore: initialize LatentSpace repository`.

### 3. Why It Changed
- Establish clean local version control, prevent accidental tracking of large model binaries or secrets, and prepare the repository for private GitHub hosting.

### 4. Files Affected
- Modified:
  - `.gitignore`
  - `android/.gitignore`
  - `README.md`
  - `CHANGELOG.md`

### 5. Testing
- Inspected `git status` and staged file list to verify no large binaries, build artifacts, or sensitive credentials are tracked.
- Verified `pubspec.lock` and Gradle wrapper files are included.

## [1.0.14] - 2026-11-27

### 1. Date
2026-11-27

### 2. What Changed
- **Final Corrections to AI Result Review, Recovery & Atomic Approval Design:**
  - Updated `docs/architecture/APPLICATION_ARCHITECTURE.md` (v1.3.0) and `docs/architecture/DATABASE_DESIGN.md` (v2.3.0).
  - **Preserved Previous Proposals During Retry:**
    - Added `attempt_number` to `pending_validation_records` and added `'superseded'` to its `status` `CHECK` constraint.
    - Replaced proposal purging on retry with marking prior attempt proposals as `'superseded'` so History preserves all previous AI proposals while isolating only the latest valid attempt (`attempt_number = core_ai_actions.attempt_count`) for approval.
  - **Strengthened Atomic Approval & Interrupted Approval Recovery:**
    - Added a 6-point pre-commit verification checklist (task awaiting approval, ownership/attempt match, valid final disposition, domain data validity, single-commit guard, and complete relational links).
    - Persisted `edited_payload` and final item dispositions atomically inside the `BEGIN IMMEDIATE TRANSACTION` ... `COMMIT` block alongside `core_ai_actions.review_report` and `pending_validation_records.proposed_payload`.
    - Documented interrupted approval recovery via SQLite WAL atomicity and idempotency guards.
  - **Corrected Android Background Claims:**
    - Removed unsupported fixed timing claims (`~5–10s` CPU throttling) and documented device/OEM variability accurately without promising uninterrupted inference after process termination.

### 3. Why It Changed
- Preserve complete historical auditability across retries, guarantee atomic durability for user edits and approvals, and ensure Android background behavior claims are accurate.

### 4. Files Affected
- Modified:
  - `docs/architecture/APPLICATION_ARCHITECTURE.md`
  - `docs/architecture/DATABASE_DESIGN.md`
  - `CHANGELOG.md`

### 5. Testing
- Cross-document consistency review of all 11 tables, constraints, lifecycles, and transaction blocks.
- Confirmed zero application source code modifications.

## [1.0.13] - 2026-11-25

### 1. Date
2026-11-25

### 2. What Changed
- **Finalized AI Result Review & Approval, Background Recovery, and Retry Specification:**
  - Updated `docs/architecture/APPLICATION_ARCHITECTURE.md` (v1.2.0) and `docs/architecture/DATABASE_DESIGN.md` (v2.2.0).
  - Standardized on the official term **AI Result Review and Approval** throughout both architectural documents.
  - Specified the complete contents of the **AI Review Report**: original request, identified intents, detected values, intended actions, proposed records, uncertain info/clarifications, and warnings.
  - Defined the unified 8-step workflow establishing that approval applies to the **complete AI task result as an all-or-nothing unit**, not individual records.
  - Specified atomic SQLite transactions (`BEGIN IMMEDIATE TRANSACTION` ... `COMMIT`) with idempotency guards and rollbacks, guaranteeing that all approved records, status updates, and foreign keys succeed or fail together.
  - Corrected Android background execution documentation: removed unconditional claims regarding `SIGKILL` on Recents removal, accurately detailing OEM variances across the 5 Android operational states without promising uninterrupted local inference after process death.
  - Strengthened retry architecture: in-place retry using `attempt_count` on `core_ai_actions` and `attempt_number` on `ai_action_events`, preserving task identity and audit history while preventing domain record duplication.
  - Evaluated and rejected an `ai_action_attempts` table as unnecessary relational overhead.

### 3. Why It Changed
- Finalize the review report structure, atomic multi-record database transactions, nuanced Android background execution realities, and idempotent retry architecture prior to implementation.

### 4. Files Affected
- Modified:
  - `docs/architecture/APPLICATION_ARCHITECTURE.md`
  - `docs/architecture/DATABASE_DESIGN.md`
  - `CHANGELOG.md`

### 5. Testing
- Cross-document validation between Application Architecture and Database Design specifications.
- SQLite transaction and DDL syntax validation.

## [1.0.12] - 2026-11-25

### 1. Date
2026-11-25

### 2. What Changed
- **Reconciliation & Correction of Application & Database Architecture Documents:**
  - Synchronized `docs/architecture/APPLICATION_ARCHITECTURE.md` (v1.1.0) and `docs/architecture/DATABASE_DESIGN.md` (v2.1.0) to eliminate discrepancies across table names, schema definitions, and lifecycles.
  - Standardized on an identical **11-table SQLite inventory** across both specifications:
    1. `core_ai_actions`
    2. `ai_action_events`
    3. `pending_validation_records`
    4. `domain_finance_ledger`
    5. `domain_admin_tasks`
    6. `schedule_events`
    7. `reminders`
    8. `user_context_memory`
    9. `memory_embeddings`
    10. `action_dependencies`
    11. `intent_registry`
  - **Resolved Validation Storage Conflict:**
    - Selected the dedicated staging table `pending_validation_records` to store individual AI-proposed records with domain linkage, foreign keys, and status tracking, rather than storing them solely as untyped JSON in `core_ai_actions`. Documented reasons: enables domain-specific querying, granular per-item editing, partial approvals across multi-intent queries, and explicit foreign key audit trails.
  - **Standardized AI Task Lifecycle:**
    - Formalized the exact 11-step lifecycle from request creation through execution, progress logging, staging, user review, approval/rejection, and persistent domain commit.
  - **Action Event Logging Rules:**
    - Specified observable milestone event types; explicitly prohibited logging private internal chain-of-thought or high-frequency per-token writes.
  - **Background Execution & Crash Recovery:**
    - Distinguished the 5 practical Android operational states (chat exit, app backgrounding, swiped from recents, Low Memory Killer, force stop).
    - Specified in-place retry architecture with `attempt_count` tracking and idempotent crash recovery upon app launch without duplicate domain insertions.
    - Explained why a Foreground Service is not currently necessary.
  - **History Architecture:**
    - Documented History as an independent administrative activity inspection feature housed under Profile (independent of chat UI).

### 3. Why It Changed
- Ensure both architecture specifications describe the exact same system design, relational tables, lifecycles, and failure recovery protocols.

### 4. Files Affected
- Modified:
  - `docs/architecture/APPLICATION_ARCHITECTURE.md`
  - `docs/architecture/DATABASE_DESIGN.md`
  - `CHANGELOG.md`

### 5. Testing
- Cross-document verification: Validated exact matching of table names, schemas, constraints, and lifecycle states between both documents.
- SQLite DDL syntax validation.

## [1.0.11] - 2026-11-25

### 1. Date
2026-11-25

### 2. What Changed
- **Comprehensive Database Architecture Specification:**
  - Created `docs/architecture/DATABASE_DESIGN.md` establishing the complete SQLite database specification.
  - Retained and modernized the 7 existing design tables (`core_ai_actions`, `domain_finance_ledger`, `domain_admin_tasks`, `user_context_memory`, `memory_embeddings`, `action_dependencies`, `intent_registry`).
  - Added 3 new normalized tables:
    - `ai_action_events`: Dedicated activity and progress logging table tracking observable milestones for AI tasks, supporting real-time updates and activity log reconstruction without storing private internal chain-of-thought.
    - `schedule_events`: Calendar time-blocked events with start/end timestamps and Android `CalendarContract` two-way synchronization fields.
    - `reminders`: Time-based notification alert triggers with Android notification IDs and task/event linkage.
  - Decoupled task execution status (`pending`, `running`, `completed`, `failed`, `interrupted`, `cancelled`) from user validation status (`not_required`, `pending`, `approved`, `rejected`, `edited_and_approved`).
  - Replaced single `inferred_domain` in `core_ai_actions` with `target_domains` (JSON array) and structured output staging to natively support multiple domain records from a single user prompt.
  - Enforced monetary precision using integer minor currency units (`amount_minor`) alongside ISO 4217 codes.
  - Defined practical Android background execution limits and designed a deterministic crash recovery protocol for interrupted AI tasks upon app restart.
  - Formulated the History feature architecture as an AI task inspection ledger accessible from the Profile screen (independent of chat UI).
  - Specified complete SQLite-compatible DDL schemas, constraints, foreign key delete rules, WAL mode pragmas, and indexing strategies.

### 3. Why It Changed
- Finalize the core database design and AI task execution/recovery architecture prior to database implementation.

### 4. Files Affected
- Created:
  - `docs/architecture/DATABASE_DESIGN.md`
- Modified:
  - `CHANGELOG.md`

### 5. Testing
- Verified DDL syntax against SQLite 3 standards.
- Verified foreign key relationships, cascade matrix, check constraints, and index definitions.
- Confirmed strict compliance with `AGENTS.md` and offline-first principles.

## [1.0.10] - 2026-11-25

### 1. Date
2026-11-25

### 2. What Changed
- **Comprehensive Application Architecture Specification:**
  - Created `docs/architecture/APPLICATION_ARCHITECTURE.md` defining the complete architecture for LatentSpace as an offline-first personal and financial assistant.
  - Clearly separated implemented components (Flutter shell, LiteRT-LM runtime, SAF model importer, testing screen) from proposed domain features.
  - Specified feature-based modular architecture across `dashboard`, `tasks`, `schedule`, `reminders`, `finance`, `assistant`, and `validation`.
  - Defined Riverpod state management patterns with unidirectional reactive data flow and repository abstraction.
  - Detailed the on-device AI Assistant pipeline using Google Gemma 4 E2B IT via LiteRT-LM, including intent classification, Generative Information Extraction (GIE), strict JSON formatting, multi-intent decomposition, and Taglish colloquial handling.
  - Designed the unified multimodal input pipeline combining text input, on-device Speech-to-Text (STT), and receipt OCR.
  - Established a strict 6-step Human-in-the-Loop (HITL) validation workflow ensuring zero unconfirmed database writes.
  - Proposed complete SQLite schema across 8 relational tables (`conversations`, `chat_messages`, `pending_validation_records`, `expense_categories`, `expenses`, `tasks`, `schedule_events`, `reminders`) with foreign key constraints.
  - Outlined local-first offline operation and two-way Android Calendar Provider synchronization with Last-Write-Wins conflict resolution.
  - Documented the UI architecture featuring the Dashboard hub, floating navigation bar, elevated circular assistant button, and expandable draggable chat bottom sheet.
  - Defined security architecture covering SQLCipher local encryption, biometric gating for financial data, and permission handling.

### 3. Why It Changed
- Provide the complete architectural blueprint and engineering specification for LatentSpace prior to implementing domain features and persistent storage.

### 4. Files Affected
- Created:
  - `docs/architecture/APPLICATION_ARCHITECTURE.md`
- Modified:
  - `CHANGELOG.md`

### 5. Testing
- Verified document structure, mermaid diagram syntax, and alignment with `AGENTS.md` and `AI_RUNTIME_DESIGN.md`.

## [1.0.9] - 2026-11-24

### 1. Date
2026-11-24

### 2. What Changed
- **Resolved Duplicate Model Entry & Dropdown Value Crash:**
  - Diagnosed root causes:
    - `ModelDescriptor` lacked value-based equality (`operator ==` and `hashCode`), causing reference mismatch between newly imported model objects and models re-scanned from disk during `refreshModels()`.
    - Flutter's `DropdownButtonFormField` asserted that the current selected value matches exactly one item in the dropdown list (`items.where((item) => item.value == value).length == 1`). When the reference mismatch occurred, `length == 0`, triggering Flutter's assertion error: *"There should be exactly one item with [DropdownButton]'s value: $value. Either zero or 2 or more [DropdownMenuItem]s were detected with the same value, respectively."*
  - **Android Native SAF Importer (`ModelImportChannelHandler.kt`):**
    - Switched from `absolutePath` to `canonicalPath` (`targetFile.canonicalPath` and `file.canonicalPath`) to ensure consistent, canonical paths across all file access points.
  - **Model Descriptor (`ModelDescriptor.dart`):**
    - Documented `id` as canonical file path.
    - Implemented value-based `operator ==` and `hashCode` based on `modelPath`.
  - **Model File Manager (`ModelFileManager.dart`):**
    - Ensured `id` is consistently set to the canonical model path for all imported and discovered models.
  - **AI Runtime Test Controller (`AiRuntimeTestNotifier`):**
    - Added `_deduplicateModels()` to ensure lists of models never contain duplicate entries for the same canonical path.
    - Updated `pickAndImportModel()` to perform an atomic state transition, deduplicating the combined list and selecting the matching model instance.
    - Updated `refreshModels()` to preserve the currently selected model by canonical path across refreshes.
    - Added `selectModelByPath(String path)`.
  - **AI Runtime Test UI (`AiRuntimeTestPage`):**
    - Configured `DropdownButtonFormField<String>` using unique `model.modelPath` as value with `isExpanded: true` to prevent layout overflow.
    - Added safe disambiguation for models with identical display names by displaying `${model.displayName} (${model.modelPath})`.
    - Keyed dropdown dynamically with `ValueKey('model_dropdown_${selectedPath}_${uniqueMap.length}')` to handle state transitions safely.
    - Extracted `StatusChip` into `lib/features/testing/widgets/status_chip.dart` to maintain `AiRuntimeTestPage` strictly under 300 lines (298 lines).
  - **Testing & Verification:**
    - Created `test/features/testing/ai_runtime_test_deduplication_test.dart` with 5 targeted test cases:
      1. Importing one model creates exactly one model entry.
      2. Refreshing the model list does not create duplicates.
      3. Reopening the screen does not create duplicates.
      4. Two different files with the same display filename are handled safely without dropdown assertion errors.
      5. Selected model remains valid and preserved after refreshing the list.
    - Built debug APK and updated `/root/Downloads/latentspace-debug.apk`.

### 3. Why It Changed
- Fix the regression where importing a `.litertlm` file caused a duplicate item error in the temporary AI runtime test screen dropdown.

### 4. Files Affected
- Created:
  - `lib/features/testing/widgets/status_chip.dart`
  - `test/features/testing/ai_runtime_test_deduplication_test.dart`
- Modified:
  - `android/app/src/main/kotlin/com/example/latentspace/ModelImportChannelHandler.kt`
  - `lib/core/ai/runtime/model_manager/model_descriptor.dart`
  - `lib/core/ai/runtime/model_manager/model_file_manager.dart`
  - `lib/features/testing/controllers/ai_runtime_test_controller.dart`
  - `lib/features/testing/pages/ai_runtime_test_page.dart`
  - `test/core/ai/runtime/litert_engine_test.dart`
  - `CHANGELOG.md`

### 5. Testing
- `flutter analyze`: Passed with 0 issues.
- `flutter test`: Passed (20/20 unit, widget, and platform channel tests passed).
- `flutter build apk --debug`: Succeeded in 35.9s.
- APK verified: `/root/Downloads/latentspace-debug.apk` (216 MB).

## [1.0.8] - 2026-11-23

### 1. Date
2026-11-23

### 2. What Changed
- **Storage Access Framework (SAF) Model Importer (Android Native):**
  - Created `ModelImportChannelHandler.kt` handling platform channels `com.latentspace/model_import` and `com.latentspace/import_progress`.
  - Enables user-driven `.litertlm` model file selection via Android Storage Access Framework (`ACTION_OPEN_DOCUMENT`) without requiring ADB.
  - Implemented buffered stream copy (256 KB buffer) directly from `content://` URI to `context.filesDir/models/litert/`, verifying available storage headroom beforehand and reporting live copy progress without loading model bytes into Dart VM memory.
  - Wired activity result lifecycle and SAF handling in `MainActivity.kt`.
- **Model File Manager Service (Dart Layer):**
  - Created `ModelFileManager` in `lib/core/ai/runtime/model_manager/model_file_manager.dart` managing file picker invocations, progress event listening, listing imported models, and file deletion.
- **Temporary AI Runtime Testing Screen:**
  - Created `AiRuntimeTestState` in `lib/features/testing/models/ai_runtime_test_state.dart`.
  - Created `AiRuntimeTestNotifier` with Riverpod in `lib/features/testing/controllers/ai_runtime_test_controller.dart` managing model selection, loading, prompt dispatching, live stream reception, cancellation, and error handling.
  - Created `AiRuntimeTestPage` in `lib/features/testing/pages/ai_runtime_test_page.dart` presenting model import with progress bar, model loading/unloading, prompt text input with generate/cancel/clear controls, live streamed output viewer, and runtime status cards.
  - Added entry button on `HomePage` to launch the testing screen.
- **Testing & Verification:**
  - Added unit and widget tests in `test/features/testing/ai_runtime_test_screen_test.dart` verifying navigation, initial state, model loading, stream collection, and cancellation.
  - Built updated debug APK (`latentspace-debug.apk`) copied to `/root/Downloads/latentspace-debug.apk`.

### 3. Why It Changed
- Build a temporary testing UI allowing complete interactive verification of the LiteRT-LM on-device inference runtime directly on physical Android devices (Xiaomi Pad 8) without requiring ADB commands.

### 4. Files Affected
- Created:
  - `android/app/src/main/kotlin/com/example/latentspace/ModelImportChannelHandler.kt`
  - `lib/core/ai/runtime/model_manager/model_file_manager.dart`
  - `lib/features/testing/models/ai_runtime_test_state.dart`
  - `lib/features/testing/controllers/ai_runtime_test_controller.dart`
  - `lib/features/testing/pages/ai_runtime_test_page.dart`
  - `test/features/testing/ai_runtime_test_screen_test.dart`
- Modified:
  - `android/app/src/main/kotlin/com/example/latentspace/MainActivity.kt`
  - `lib/features/home/pages/home_page.dart`
  - `CHANGELOG.md`

### 5. Testing
- `flutter analyze`: Passed with 0 issues.
- `flutter test`: Passed (14/14 tests passed across widget, unit, and platform channel suites).
- `flutter build apk --debug`: Succeeded (APK assembled in 37.9s).

## [1.0.7] - 2026-11-23

### 1. Date
2026-11-23

### 2. What Changed
- **Immediate Cancellation Dispatch:**
  - Optimized `handleCancel` in `InferenceChannelHandler.kt` to invoke `conversation.cancelProcess()` synchronously on the calling thread without queueing behind the worker thread's active generation loop, ensuring immediate C++ inference interruption.
- **Enhanced Storage & Model File Validation:**
  - Added truncation check (`file.length() < 100MB`) returning `LOAD_FAILED` if a model file is incomplete.
  - Added explicit storage headroom enforcement (`usableSpace < 256MB`) returning `ERR_INSUFFICIENT_STORAGE`.
- **Thread Safety Hardening:**
  - Decorated shared state references (`engine`, `conversation`, `generationJob`, `isGenerating`, `wasCancelled`) with `@Volatile` ensuring thread visibility across the platform thread and single-threaded worker executor.
- **Physical Device Readiness:**
  - Prepared step-by-step test protocol and ADB installation runbooks for physical device inference on the Xiaomi Pad 8.

### 3. Why It Changed
- Final code review prior to physical hardware testing: ensure cancellation immediately breaks native inference, prevent thread race conditions, validate storage thresholds, and document the physical execution protocol.

### 4. Files Affected
- Modified:
  - `android/app/src/main/kotlin/com/example/latentspace/InferenceChannelHandler.kt`
  - `CHANGELOG.md`

### 5. Testing
- `flutter analyze`: Passed with 0 issues.
- `flutter test`: Passed (9/9 tests passed).
- `flutter build apk --debug`: Succeeded (APK assembled in 35.7s).

## [1.0.6] - 2026-11-23

### 1. Date
2026-11-23

### 2. What Changed
- **Package Name & Path Reconciliation:**
  - Verified `applicationId` as `com.example.latentspace` across `android/app/build.gradle.kts` and Kotlin declarations.
  - Replaced legacy `/data/user/0/com.latentspace/` references in `docs/architecture/AI_RUNTIME_DESIGN.md` with `com.example.latentspace`.
  - Updated `InferenceChannelHandler.kt` to dynamically resolve model paths using Android `context.filesDir`.
  - Added `getDefaultModelDir` channel method and Dart client support.
- **Model Installation Protocol & Pre-Load Validation:**
  - Corrected model installation guidance in documentation and Dart code: documented debug installation via `adb exec-out run-as com.example.latentspace ...` or `/data/local/tmp/` staging (replacing the invalid assumption that direct `adb push` can write to root-restricted `/data/user/0/`).
  - Implemented pre-load file validation in Kotlin: verified file existence (`file.exists()`), readability permissions (`file.canRead()`), and available storage space (`parentFile.usableSpace`) before loading.
- **LiteRT-LM API Alignment (Conversation vs. Session):**
  - Confirmed and verified LiteRT-LM 0.19.1 Kotlin API methods using direct byte-code inspection.
  - Refactored `InferenceChannelHandler.kt` to use the higher-level `Conversation` API (`engine.createConversation(ConversationConfig())`) and `sendMessageAsync` with Kotlin Flow streaming.
  - Verified that no deprecated methods are used.
- **Thread Concurrency & Resource Ownership:**
  - Established dedicated single-threaded worker executor (`litert-runtime-worker`) that strictly owns `Engine` and `Conversation` lifecycle.
  - Conordinated initialization, generation, cancellation, and cleanup sequentially on the worker thread.
  - Implemented atomic `closeEngineInternal()` preventing double-close calls and ensuring no resources are released while generation is active.
- **Cancellation & State Recreation:**
  - Implemented cancellation via `conversation.cancelProcess()` and coroutine job cancellation.
  - Implemented safe conversation reset (`recreateConversationSafe()`) upon cancellation so subsequent requests start from a clean conversation state without needing a model reload.
- **Testing:**
  - Added comprehensive Dart unit and platform-channel mock test suite in `test/core/ai/runtime/litert_engine_test.dart` testing `loadModel`, error handling (`FILE_NOT_FOUND`, `MODEL_NOT_LOADED`), directory resolution, stream token handling with `endOfStream` sentinel, and cancellation delegation.

### 3. Why It Changed
- Perform Phase 1 final integration review: fix sandbox permission assumptions, improve thread safety and resource lifecycle, adopt the recommended Conversation API, and add thorough unit test coverage.

### 4. Files Affected
- Created:
  - `test/core/ai/runtime/litert_engine_test.dart`
- Modified:
  - `android/app/src/main/kotlin/com/example/latentspace/InferenceChannelHandler.kt`
  - `android/app/src/main/kotlin/com/example/latentspace/MainActivity.kt`
  - `lib/core/ai/runtime/engines/litert/litert_engine.dart`
  - `docs/architecture/AI_RUNTIME_DESIGN.md`
  - `CHANGELOG.md`

### 5. Testing
- `flutter analyze`: Passed with 0 issues.
- `flutter test`: Passed (9/9 unit and widget tests passed).
- `flutter build apk --debug`: Succeeded (APK assembled in 36.3s).

## [1.0.5] - 2026-11-23

### 1. Date
2026-11-23

### 2. What Changed
- **Architecture Specification Corrections (`docs/architecture/AI_RUNTIME_DESIGN.md`):**
  - Updated Android memory management strategy: replaced reliance on `TRIM_MEMORY_RUNNING_MODERATE/LOW/CRITICAL` (no longer delivered from Android 14+) with supported signals (`ActivityManager.getMemoryInfo()` polling on a background thread, `Debug.MemoryInfo`, `onLowMemory()`, and `onTrimMemory(TRIM_MEMORY_COMPLETE/UI_HIDDEN)`).
  - Clarified model eviction safety: eviction requests are dispatched to the runtime background worker; models are never unloaded while active inference is executing.
  - Removed unverified MTP acceptance rate percentage claims (65–85%, 30–50%), stipulating empirical benchmarking per device, backend, and task domain.
  - Pinned LiteRT-LM Android dependency to stable release `0.19.1` (released November 2026), documenting compatibility with AGP 9.3.1 and Kotlin 2.4.20.
  - Clarified KV cache behavior: 28 sliding-window layers maintain bounded ring buffers (512 tokens), while 7 global full-attention layers scale with context.
- **LiteRT-LM Android Integration (Proof of Concept):**
  - Added LiteRT-LM dependency (`com.google.ai.edge.litertlm:litertlm-android:0.19.1`) to `android/app/build.gradle.kts`.
  - Added optional native library declarations (`libvndksupport.so`, `libOpenCL.so`) in `android/app/src/main/AndroidManifest.xml` for OpenCL GPU delegate support.
  - Created `InferenceChannelHandler.kt` handling platform channels `com.latentspace/inference` (`loadModel`, `generate`, `cancel`, `closeEngine`) and `com.latentspace/token_stream` (streaming token output).
  - Wired channel registration and lifecycle management in `MainActivity.kt`.
- **Flutter Core AI Runtime Layer:**
  - Created `InferenceEngine` abstract interface and `InferenceEngineException` in `lib/core/ai/runtime/interfaces/inference_engine.dart`.
  - Created `ModelDescriptor` data class in `lib/core/ai/runtime/model_manager/model_descriptor.dart`.
  - Implemented `LiteRtEngine` in `lib/core/ai/runtime/engines/litert/litert_engine.dart` connecting to native channels via asynchronous streaming (`Stream<String>`).

### 3. Why It Changed
- Implement Phase 1 of the AI Runtime plan: finalize technical corrections to the architectural design document and establish a minimal LiteRT-LM proof of concept connecting Flutter and native Android without modifying user-facing UI or adding unnecessary third-party packages.

### 4. Files Affected
- Created:
  - `android/app/src/main/kotlin/com/example/latentspace/InferenceChannelHandler.kt`
  - `lib/core/ai/runtime/interfaces/inference_engine.dart`
  - `lib/core/ai/runtime/model_manager/model_descriptor.dart`
  - `lib/core/ai/runtime/engines/litert/litert_engine.dart`
- Modified:
  - `docs/architecture/AI_RUNTIME_DESIGN.md`
  - `android/app/build.gradle.kts`
  - `android/app/src/main/AndroidManifest.xml`
  - `android/app/src/main/kotlin/com/example/latentspace/MainActivity.kt`
  - `CHANGELOG.md`

### 5. Testing
- `flutter analyze`: Passed with 0 issues.
- `flutter test`: Passed (1/1 smoke tests passed).
- `flutter build apk --debug`: Succeeded (`build/app/outputs/flutter-apk/app-debug.apk` built in 54.6s).


## [1.0.4] - 2026-11-23

### 1. Date
2026-11-23

### 2. What Changed
- Corrected Gemma 4 E2B IT exact architecture specification in `docs/architecture/AI_RUNTIME_DESIGN.md`: 35 total hidden layers, hybrid attention with 28 local sliding-window layers (512 tokens window) and 7 global full-attention layers.
- Removed inaccurate generic linear KV cache formulas, noting that cache memory must be measured directly from runtime allocations due to sliding-window ring buffers.
- Corrected LiteRT-LM GPU backend documentation: identified support as OpenCL and OpenGL ES (not Vulkan), and specified required `AndroidManifest.xml` native library declarations (`libOpenCL.so`, `libvndksupport.so`).
- Refined MTP recommendations: documented task entropy sensitivity (code/summarization vs. high-entropy chat), requirement for bundle-level MTP support, and testing MTP on CPU and GPU separately.
- Enhanced memory management: removed unverified 70% limit and hardcoded thresholds, establishing a progressive eviction sequence (unload MTP drafter first, then truncate idle caches) driven by Android `ComponentCallbacks2` memory trims and `ActivityManager.MemoryInfo`.
- Pinned LiteRT-LM target dependency to `0.18.0` in the Android Gradle specification, verified against the project's AGP 9.3.1 and Kotlin 2.4.20 setup.
- Structured comprehensive benchmark protocol recording 10 parameters across model details, TTFT, TPS, peak RAM, thermals, and output quality across 4 task domains.

### 3. Why It Changed
- Finalize the technical design document with accurate, verified model architectural facts, corrected runtime backend details, and realistic memory and benchmarking controls.

### 4. Files Affected
- Modified:
  - `docs/architecture/AI_RUNTIME_DESIGN.md`
  - `CHANGELOG.md`

### 5. Testing
- Verified architecture against official Google Gemma 4 E2B IT model configuration (`num_hidden_layers: 35`, sliding window: 512, GQA), LiteRT-LM Android OpenCL native library specifications, and Android Gradle setup.

## [1.0.3] - 2026-11-23

### 1. Date
2026-11-23

### 2. What Changed
- Revised `docs/architecture/AI_RUNTIME_DESIGN.md` to provide equal, rigorous evaluation of LiteRT-LM (Google AI Edge) and llama.cpp (ggml-org).
- Clarified native integration trade-offs (Platform Channels for LiteRT-LM vs. Dart FFI for llama.cpp) and corrected memory transfer characteristics (confirming `Dart_PostCObject` copies data into the Dart VM heap).
- Replaced hardcoded memory thresholds with dynamic, measurement-based calculations incorporating model weights, KV cache sizing formulas, and Android `ActivityManager.MemoryInfo` safety thresholds.
- Specified distinct model formats (GGUF vs. `.litertlm`), storage topologies, and integrity verification protocols.
- Structured a standardized 4-configuration benchmark protocol across the Realme RMX3085 (Helio G95) and Xiaomi Pad 8 (Snapdragon 8s Gen 4).
- Added an explicit separation table between confirmed technical facts and assumptions requiring hardware verification.
- Recommended a staged implementation order (testing LiteRT-LM first as the official baseline, followed by llama.cpp).

### 3. Why It Changed
- Refine the architectural blueprint with measurement-driven rigor, eliminate unsupported assumptions, and prepare a verifiable benchmark strategy before native code implementation.

### 4. Files Affected
- Modified:
  - `docs/architecture/AI_RUNTIME_DESIGN.md`
  - `CHANGELOG.md`

### 5. Testing
- Verified architecture against Google AI Edge LiteRT-LM documentation, llama.cpp Gemma 4 MTP references, and Flutter platform integration specifications.

## [1.0.2] - 2026-11-23

### 1. Date
2026-11-23

### 2. What Changed
- Created comprehensive AI Runtime Technical Architecture and Implementation Plan in `docs/architecture/AI_RUNTIME_DESIGN.md`.
- Specified target device envelopes (Xiaomi Pad 8 vs Realme RMX3085) with strict physical RAM boundaries.
- Defined integration architecture connecting Flutter to native C++ inference via Dart FFI and background isolates.
- Formulated Gemma 4 E2B IT and Gemma 4 E2B IT Assistant Multi-Token Prediction (MTP) lifecycle, validation, and fallback mechanisms.
- Established benchmark protocol across 10 hardware and performance metrics.

### 3. Why It Changed
- Provide a rigorous, modular, offline-first technical specification before implementing native inference code or integrating models.

### 4. Files Affected
- Created:
  - `docs/architecture/AI_RUNTIME_DESIGN.md`
- Modified:
  - `CHANGELOG.md`

### 5. Testing
- Verified architecture against Flutter 3.50.0 Dart FFI capabilities, Android NDK CMake patterns, and Gemma 4 MTP speculative decoding specifications.

## [1.0.1] - 2026-11-23

### 1. Date
2026-11-23

### 2. What Changed
- Removed unused dependency `cupertino_icons` from `pubspec.yaml` and resolved lockfile.
- Updated `README.md` to reflect the cleaned direct dependency manifest.

### 3. Why It Changed
- `cupertino_icons` was an unnecessary template dependency. The application targets Android using Material 3 UI (`material_ui`) and has no references to Cupertino icons.

### 4. Files Affected
- Modified:
  - `pubspec.yaml`
  - `pubspec.lock`
  - `README.md`
  - `CHANGELOG.md`

### 5. Testing
- `flutter pub get`: Removed `cupertino_icons` from locked dependencies.
- `flutter analyze`: Passed with 0 issues.
- `flutter test`: Passed (1/1 tests passed).

## [1.0.0] - 2026-11-23

### 1. Date
2026-11-23

### 2. What Changed
- Removed the deprecated test Flutter application (`my_flutter_app`).
- Initialized fresh Flutter project `latentspace` targeting Android.
- Configured Riverpod (`flutter_riverpod` ^3.5.0) as the application state management architecture.
- Established clean feature-based modular structure with initial core constants, Material 3 theming, and landing screen (`HomePage`).
- Added widget smoke testing verifying application startup and Riverpod initialization.
- Added comprehensive documentation and build instructions in `README.md`.

### 3. Why It Changed
- Set up a clean, production-ready foundation for the LatentSpace on-device AI agent platform following the global development guidelines in `AGENTS.md`.

### 4. Files Affected
- Deleted:
  - `/root/development/projects/my_flutter_app/` (entire legacy test project)
- Created:
  - `lib/main.dart`
  - `lib/app.dart`
  - `lib/core/constants/app_constants.dart`
  - `lib/core/theme/app_theme.dart`
  - `lib/features/home/pages/home_page.dart`
  - `test/widget_test.dart`
  - `README.md`
  - `CHANGELOG.md`
- Modified:
  - `pubspec.yaml` (added `flutter_riverpod: ^3.5.0` dependency, updated metadata)

### 5. Testing
- `flutter doctor`: Verified Flutter 3.50.0, Dart 3.14.0, Android SDK 36.0.0, Java 17 toolchain healthy.
- `flutter pub get`: Resolved and fetched all project dependencies without conflict.
- `flutter analyze`: Passed with 0 issues.
- `flutter test`: Passed (1/1 test passed: `LatentSpace smoke test verifying title display`).
- `flutter build apk --debug`: Succeeded, output APK generated at `build/app/outputs/flutter-apk/app-debug.apk`.
