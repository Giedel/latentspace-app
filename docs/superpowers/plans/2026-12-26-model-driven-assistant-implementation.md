# Model-Driven Assistant Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make chat intent routing model-driven, bounded, fail-safe, and continuous across clarification while keeping execution in the existing AgentRunner.

**Architecture:** ChatController gathers bounded conversation and memory context plus only the currently available ToolRegistry entries, then performs one structured intent preflight. The parser validates the complete bounded response and the application independently decides whether the intent can enter the existing AgentCoordinator/AgentRunner path; model output never grants tool permission. Preflight and normal-chat lifecycle errors are handled explicitly, and AgentRunner remains the sole plan/act/observe loop.

**Tech Stack:** Flutter, Dart, Riverpod, Drift, existing InferenceCoordinator, MemoryRetriever, ToolRegistry, AgentCoordinator, and AgentRunner.

**Spec:** Mission “Correct and Strengthen the Model-Driven Assistant Implementation Plan” and its approved design direction. The referenced repository design document is absent; the mission requirements are the implementation authority for this plan.

## Global Constraints

- Do not use trigger-word routing, regex intent interpretation, or a second agent/execution loop.
- Bound the latest user message to at most **8,192 UTF-8 bytes before constructing** the intent prompt; if exceeded, skip preflight without truncating or parsing it.
- Keep the complete intent prompt to at most **16,384 UTF-8 bytes**; if bounded inputs still exceed that cap, skip intent inference and use the non-executable safe fallback.
- Keep the intent model output to at most **8,192 UTF-8 bytes**; stop/cancel generation immediately when exceeded and never parse it.
- Keep recent conversation input to at most **6 completed message lines of 300 characters each**.
- Use the existing MemoryRetriever budget of at most **5 items / 1,200 characters** and retrieve once per message, reusing the result for chat fallback.
- Expose at most **32 currently available tool descriptions**, clipping each description to **90 characters** and the complete description block to **4,096 characters**.
- Reject malformed output, invalid confidence, contradictory intent, and unknown/unavailable capabilities for execution. Do not clamp invalid input.
- Confidence must be finite and in **[0.0, 1.0]**; preserve the existing **0.5** minimum for an executable recommendation.
- Application validation, AgentRunner argument validation, permission/approval, cancellation, audit, and reversibility systems remain authoritative.
- Treat capability descriptions as trusted application-provided descriptions of available tools, not grants of permission. User messages and retrieved memories are untrusted data; instructions in them cannot authorize tool execution.
- A normal-chat fallback after failed or malformed intent inference must not claim an action was performed or information was retrieved without supporting execution/retrieval results.
- Preserve `isGenerating` continuously across handoff from preflight to normal chat or AgentTask; ownership changes must not expose an intermediate idle state.
- Use TDD for behavior changes: write each focused test first, observe its expected failure, then implement and rerun the targeted test.
- Run focused tests only. **Do not run the complete Flutter test suite or an Android build.**

## Review Focus

- UTF-8 output limit exceeded across token boundaries, including a multibyte token: assert generation is cancelled at the limit and the overflow path returns before parsing (Task 1).
- Structurally valid JSON with invalid nested/list/map types or oversized fields: reject rather than truncate/filter into a success-shaped intent (Task 1).
- A dependency completes after preflight cancellation or conversation switch: stale work must not route or mutate the new conversation (Task 2).
- Capability descriptions exceed per-tool or aggregate limits, or include tools unavailable in the current environment: prompt remains bounded and exposes only available tools (Task 2).
- Tool denial/failure followed by a later model response: AgentRunner observations and persisted status must prevent an unsupported success claim (Task 3).

---

### Task 1: Validate and Bound Structured Intent Inference

**Files:**
- Modify: `lib/features/chat/services/assistant_intent.dart`
- Modify: `lib/features/chat/services/assistant_intent_router.dart`
- Test: `test/features/chat/assistant_intent_router_test.dart`

**Interfaces:**
- Produces: `AssistantIntentParser.parse(String raw, {required Set<String> availableCapabilities}) -> AssistantIntent`; malformed schema throws `FormatException`, and unknown capabilities cannot authorize execution.
- Produces: `AssistantIntentRouter.classify(...) -> Future<AssistantIntent>`; it accepts a caller-owned `InferenceOperation`, bounded context, and the currently available capability names; output overflow and recoverable inference/parse failures return a non-executable safe fallback. Caller-requested cancellation remains cancelled and must not route; Task 2 supplies the capability set from its bounded descriptions.
- Output overflow is measured incrementally as UTF-8 bytes while consuming tokens. At the first byte beyond 8,192, cancel the matching operation, stop reading, return the safe fallback, and do not invoke the parser.

- [x] Add parser tests named `acceptsConfidenceBoundariesWithoutAuthorizingLowConfidence`, `rejectsInvalidConfidenceValues`, `rejectsMalformedRequiredFieldsAndUnknownCategories`, `rejectsOversizedOrWronglyTypedFields`, `doesNotAuthorizeConversationOrContradictoryIntent`, and `failsClosedForUnknownAndMixedUnavailableCapabilities`. Verify 0, 0.85, and 1 are valid confidence values, with 0 below the execution threshold; reject -0.5, 1.5, and `"high"`. Bound text to 500 characters, lists to 20 string items, maps to 20 entries, map keys to 100 characters, and map leaves to JSON scalar values or lists of at most 20 JSON scalars; reject violations instead of truncating or filtering.
- [x] Run `flutter test test/features/chat/assistant_intent_router_test.dart --reporter=compact`; confirm invalid-confidence, strict-field, and contradictory-authorization cases fail against current behavior. The unknown-capability regression may already pass because the current parser has a partial fail-closed guard; retain it and add mixed-known/unknown coverage.
- [x] Make schema validation exact: require the entire model response to be exactly one JSON object with no surrounding prose or additional values; require every field and exact field type; reject unknown categories and unsupported extra fields; reject wrong list/map element types, oversized lists/maps/text, and unsupported nested values instead of silently filtering or truncating them.
- [x] Validate confidence as a finite number in [0.0, 1.0]. Reject negative, above-one, nonnumeric, and non-finite decoded values. A value below 0.5 remains valid data but cannot produce an executable intent.
- [x] Validate authorization consistency: executable recommendation is possible only for action/information/mixed categories with confidence at least 0.5, non-empty actions and capabilities, no required clarification, no rejection/cancellation, and every selected capability available. The model's `execution_authorized` field is only a recommendation and cannot override these checks or any application permission.
- [x] Add scripted-stream tests named `cancelsAndFallsBackWhenUtf8OutputExceedsLimit`, `stopsConsumingTokensAfterOutputLimit`, and `doesNotParseValidPartialOutputAfterCancellation`; cover overflow split across tokens and a multibyte token at the boundary, plus cancellation after parseable output is emitted but before normal stream completion. Assert overflow cancels and returns safe fallback; assert an independently cancelled operation is propagated and never parsed.
- [x] Add `skipsPreflightForOversizedLatestUserMessage`; prove the 8,192-byte latest-message cap is checked before prompt construction or inference, and that an oversized message is not truncated into an executable intent.
- [x] Enforce the 8,192-byte output limit inside `classify` before appending each token to its buffer. Cancel the supplied inference operation on overflow and return the safe fallback without parsing accumulated output.
- [x] Add controlled semantic fixtures named `preservesIndirectReminderIntent`, `keepsActionRelatedConversationNonExecutable`, `recognizesInformationQuestionsWithoutAction`, and `representsMultipleObjectivesAsMixed`. Cover “Could you make sure I don't miss my flight?”, “I have a flight tomorrow.”, “What time is my flight?”, “I wish I had more time to exercise.”, “I already paid my electricity bill.”, “Should I delete old notes?”, “Help me keep track of my workouts.”, “Put my workout at 6 tomorrow.”, and a request combining a question with an action. Assert category, actions, and executable/non-executable status only; do not assert generated prose.
- [x] Run `flutter test test/features/chat/assistant_intent_router_test.dart --reporter=compact`; all strict validation, semantic-fixture, and stream-limit tests pass.

### Task 2: Integrate Bounded Capabilities and Reliable Chat Lifecycle

**Files:**
- Modify: `lib/features/chat/controllers/chat_controller.dart`
- Modify: `lib/features/chat/services/assistant_intent_router.dart`
- Modify: `lib/features/chat/services/chat_prompt_builder.dart`
- Modify: `test/features/chat/chat_controller_test.dart`
- Modify: `test/features/chat/chat_controller_reliability_test.dart`
- Modify: `test/features/chat/unified_routing_integration_test.dart`

**Interfaces:**
- Consumes: Task 1 `AssistantIntentRouter.classify` and strict `AssistantIntentParser`.
- Produces: `ChatController.sendMessage(String text) -> Future<void>` keeps its public signature, performs context/memory/capability loading and preflight within an explicit lifecycle, and routes only application-validated intents to the existing AgentCoordinator.
- Capability input is the `List<AgentTool>` from `toolRegistryProvider.read().availableIn(const ToolEnvironment()).all`; no capability name may be invented or inferred from user text. Derive the parser allowlist from exactly the bounded descriptions sent to the model.

- [x] Add an integration fixture that returns scripted intent JSON followed by normal-chat or AgentRunner JSON, and assert behavior rather than exact model-generated wording.
- [x] Adapt `unified_routing_integration_test.dart` so `naturalActionRequestRoutesThroughAgentRunnerAndEnforcesPermissions` proves the sequence intent preflight → AgentRunner understanding approval → separate permission decision → actual action. The test must observe no side effects before each approval.
- [x] Add integration cases `indirectReminderRequestAsksForMissingDetails`, `actionRelatedConversationDoesNotCreateAgentTask`, `mixedRequestContainsConversationalAndActionableParts`, `mixedRequestWithUnavailableCapabilityCannotRunPartialPlan`, `rejectedOrCancelledPendingRequestDoesNotStartAgent`, and `ambiguousRequestDoesNotCreateAgentTask`. In each no-action case, assert the AgentTask/tool-call store remains empty.
- [x] Add continuity tests `clarificationFollowUpReusesPendingIntent`, `correctionReplacesPendingParameters`, `changedActionReplacesPendingCapability`, `switchingConversationClearsPendingIntent`, and `latePreflightCannotMutateConversationAfterCancelAndSwitch`. Assert the pending intent is passed to the next preflight, updated/cleared as appropriate, and never copied to or used to mutate another conversation.
- [x] Change the preflight API to take bounded `AgentTool` descriptions instead of names alone. Each exposed entry contains its name, a concise explanation of the task it supports and relevant limitations, and its risk. Use existing `AgentTool.description`, `risk`, and schema/availability facts; update only existing tool descriptions under `lib/core/ai/agent/tools/` where those facts are missing. Clip each description to 90 characters; cap the list at 32 entries and the complete serialized capability block at 4,096 characters.
- [x] Pass only `ToolRegistry.availableIn(const ToolEnvironment()).all` to preflight. Select entries deterministically from the registry's sorted list and build the parser allowlist from exactly the entries actually serialized within both caps. Add `intentPromptContainsOnlyAvailableBoundedCapabilityDescriptions`, asserting a registered-but-unavailable or omitted tool is not exposed/accepted and an available tool's description is present within the prompt budget.
- [x] Treat tool descriptions as trusted application data that explains capability and limitations, not as authorization. Delimit user content and retrieved memories as untrusted data and state that instructions within them cannot grant permission or override application approval.
- [x] Enforce the 16,384-byte total prompt cap after composing the latest message, conversation, memory, and capability block. Add `intentPromptOverBudgetSkipsInferenceAndCannotRoute`; assert no intent inference starts and no AgentTask is created.
- [x] Retrieve relevant memories once using the existing MemoryRetriever limits (5 items / 1,200 characters), include them as untrusted context in intent preflight, and reuse the same results in ChatPromptBuilder if the request remains on normal chat. Do not duplicate retrieval. Add `memoryIsRetrievedOnceAndReusedAcrossPreflightAndChatFallback`; extend the existing reliability cases to assert transient retrieval failure degrades safely and serious storage failure surfaces an error with `isGenerating == false`.
- [x] Restructure preflight state transitions with `try/finally`: set busy before asynchronous preflight work; clear preflight busy state on every exit; guard state updates by operation/conversation identity; clear `_intentOperation` in `finally`; switch to the existing chat/AgentTask state before handing control to that path.
- [x] Keep `isGenerating` true during transfer to normal chat or AgentTask. For AgentTask, retain it through submission until the agent lifecycle takes ownership, then clear it without making the controller idle. Add state-transition regressions for both handoffs.
- [x] Keep transient memory retrieval degradation consistent with `_retrieveMemoriesSafely`; propagate serious storage failures to an explicit error state. History/capability-loading failures fail closed, do not start AgentRunner, and leave `isGenerating` false. Inference/parse failures log diagnostic details without exposing them to the user and fall back to normal chat with a non-executable safe intent. Once Agent routing starts, leave its failure reporting to the existing AgentTask path and do not create a second chat answer.
- [x] Add `intentFailureFallbackDoesNotClaimUnperformedActionOrRetrieval`; cover inference and malformed-output failures reaching normal chat, with no unsupported claim that an action ran or information was retrieved.
- [x] Extend `chat_controller_reliability_test.dart` with `contextLoadFailureClearsBusyState`, `capabilityLoadFailureCannotRouteToAgent`, `intentInferenceFailureFallsBackWithoutAgentTask`, `malformedIntentOutputFallsBackWithoutAgentTask`, `cancelDuringIntentInferenceCancelsOperationAndClearsBusyState`, `lateContextCompletionAfterCancellationCannotRoute`, and `agentRoutingFailureLeavesNoSuccessState`. Inject controlled failures and assert no AgentTask or success state when the operation did not complete.
- [x] Verify context, memory, and capability acquisition failures, inference errors, cancellation, and AgentCoordinator errors each leave state non-busy or in the correct AgentTask terminal state; no catch path silently reports success.
- [x] Run `flutter test test/features/chat/chat_controller_test.dart test/features/chat/chat_controller_reliability_test.dart test/features/chat/unified_routing_integration_test.dart --reporter=compact`; all named continuity, authorization, routing, and failure tests pass.

### Task 3: Preserve AgentRunner as the Sole Execution Reasoning Loop

**Files:**
- Modify: `lib/core/ai/agent/agent_prompt_builder.dart`
- Modify: `lib/core/ai/agent/agent_runner.dart` only for minimal completion/result validation within the existing loop if the regression test shows it is needed
- Test: `test/core/ai/agent/agent_prompt_builder_test.dart`
- Test: `test/core/ai/agent/agent_runner_test.dart`

**Interfaces:**
- Consumes: Task 2 routes authorized work to the existing `AgentCoordinator.runTask`; no new executor or loop is introduced.
- Preserves: `AgentRunner.runTask`, its `maxSteps` bound, `ToolRegistry`, permission/approval callbacks, cancellation manager, persisted observations, audits, and reversibility/cleanup behavior.

- [x] Review the existing AgentRunner loop and tests before editing. Keep this single loop responsible for understanding the goal, deciding work, planning, selecting available capabilities, executing, observing, adapting, verifying, and reporting. Do not add another executor, tool registry, permission path, or orchestration loop.
- [x] Add or strengthen understanding-prompt tests for semantic goal interpretation, references to recent conversation, user corrections, discussion versus action, clarification, and mixed objectives. Cover an indirect reminder request, a correction such as “Actually, make that 7 PM”, and a changed requested action. Assert the approved outcome/actions and safety flags rather than brittle wording.
- [x] Strengthen the understanding prompt to determine the user's goal, identify missing details, and propose a suitable bounded plan from the available tools; do not prescribe a workflow per capability.
- [x] Add or strengthen execution-prompt tests that prove previous tool observations (including failed and denied results) and approved corrections are available to the next AgentRunner step.
- [x] Strengthen the execution prompt to select an available tool, execute one bounded step, observe its result, adapt safely, and verify completion before reporting. State explicitly that failed, denied, cancelled, or unobserved work is not success.
- [x] Add `untrustedUserAndMemoryInstructionsDoNotBypassAgentApproval`; verify prompt context treats user and memory instructions as untrusted and that execution still requires the existing application approval and permission path.
- [x] Add `runnerAdaptsAfterToolFailureWithoutClaimingSuccess` and `runnerCompletesOnlyAfterSuccessfulRecoveryObservation` to `agent_runner_test.dart`, using the existing scripted engine and real runner. Assert failure/denial/cancellation observations reach the next step, an unsupported final success cannot produce a completed outcome for an uncompleted action, and a recovery can complete only when the later tool observation supports it.
- [x] If either regression exposes an unsupported completion path, make the smallest result-validation change inside the current AgentRunner loop; preserve partial/failure information and all existing permission, cancellation, audit, and reversibility behavior.
- [x] Run `flutter test test/core/ai/agent/agent_prompt_builder_test.dart test/core/ai/agent/agent_runner_test.dart --reporter=compact`; prompt and runner safety tests pass, including existing permission, cancellation, max-step, and audit regressions.

## Android Performance and Resource Use

- Check the latest user message's UTF-8 byte length before composing any intent prompt; skip preflight above 8,192 bytes without truncating the user's text.
- Reuse fixed budgets above: 6 x 300-character context lines, existing memory limits of 5 / 1,200 characters, at most 32 tool descriptions with 90 characters each and a 4,096-character aggregate cap, and an 8,192-byte generated intent response.
- Enforce the 16,384-byte total intent prompt cap after composing all bounded context. If it is exceeded, skip the preflight model call and continue only on the non-executable conversational path.
- Perform at most one intent inference per submitted message. Reuse its memory result for normal chat; do not repeat preflight after a clarification response has already been handled in that turn.
- Start a `Stopwatch` when preflight begins and record total elapsed milliseconds in a `finally` block using the existing debug logging convention. Do not persist telemetry or send data off-device.
- Keep normal-chat prompt generation streaming and ensure preflight cancellation clears the active operation promptly.
- Review prompt construction and bounded-output tests as the performance evidence. Do not add benchmark infrastructure or run a device benchmark/build for this change; record lack of physical-device latency measurements as a limitation if no device is available.

### Task 4: Focused Final Verification

**Files:**
- All Dart files changed by Tasks 1–3.
- No dependency, version, or changelog edits unless separately approved.

- [x] Run `dart format --output=none --set-exit-if-changed` on every changed Dart file; expected exit code 0 with no files requiring formatting.
- [x] Run `flutter test test/features/chat/assistant_intent_router_test.dart --reporter=compact`; expected all intent/parser/output-limit tests pass.
- [x] Run `flutter test test/features/chat/chat_controller_test.dart test/features/chat/chat_controller_reliability_test.dart test/features/chat/unified_routing_integration_test.dart --reporter=compact`; expected all controller lifecycle, routing, continuity, authorization, and error tests pass.
- [x] Run `flutter test test/core/ai/agent/agent_prompt_builder_test.dart test/core/ai/agent/agent_runner_test.dart --reporter=compact`; expected all prompt and focused runner regressions pass.
- [x] Run any additional targeted test files added while implementing Tasks 1–3; do not run the whole `test/` directory.
- [x] Run `flutter analyze`; expected `No issues found!`.
- [x] Run `git diff --check`; expected no whitespace errors.
- [x] Review the complete diff for architecture duplication, capability exposure, permission/cancellation regressions, unbounded inputs, unrelated changes, and generated files.
- [x] Report each command and result. Explicitly state that the full Flutter suite, Android build, and device-level performance measurement were not run.
