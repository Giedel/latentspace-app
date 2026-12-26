# Model-Driven Assistant Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace deterministic chat routing with a validated model intent preflight and preserve that intent across clarification and follow-up messages.

**Architecture:** The existing ChatController submits a bounded model preflight before normal chat streaming. Application code validates the structured JSON, applies fail-safe authorization rules, and only routes authorized information/action/mixed intents into the existing AgentCoordinator. Pending intent remains scoped to ChatState and the active conversation.

**Tech Stack:** Flutter, Dart, Riverpod, Drift, existing InferenceCoordinator and AgentRunner.

**Spec:** `docs/superpowers/specs/2026-12-26-model-driven-assistant-design.md` (the approved design is supplied in the mission attachment; the file is absent from this worktree)

## Global Constraints

- Do not use trigger-word routing or regex intent interpretation.
- The model cannot grant itself permission.
- Malformed output and inference failures must stay on the normal chat/clarification path.
- Preserve existing AgentRunner, ToolRegistry, permission, cancellation, and audit behavior.
- Keep recent conversation context and intent output bounded.
- Run focused tests only; do not run the complete Flutter test suite.

## Review Focus

- Ambiguous or clarification-required intent: never execute tools.
- Negative or rejected intent: clear pending intent and never authorize execution.
- Mixed intent: route only when validated and authorized.
- Malformed or unknown model output: fail safely.
- Conversation switching: pending intent must not leak across conversations.
- Low confidence or unknown capabilities: no tool authorization.

---

### Task 1: Restore Structured Intent Model and Parser

**Files:**
- Create: `lib/features/chat/services/assistant_intent.dart`
- Create: `lib/features/chat/services/assistant_intent_router.dart`
- Test: `test/features/chat/assistant_intent_router_test.dart`

- [ ] Restore the intent category and intent result types.
- [ ] Add model prompt construction and provider-neutral JSON parsing.
- [ ] Validate every required field and bound text, lists, maps, and confidence.
- [ ] Reject unknown categories and malformed output.
- [ ] Require confidence, clarification, rejection, and authorization agreement before enabling execution.
- [ ] Add parser tests for mixed, malformed, negative, clarification, and bounded output cases.
- [ ] Run only `test/features/chat/assistant_intent_router_test.dart`.

### Task 2: Integrate Intent Preflight in ChatController

**Files:**
- Modify: `lib/features/chat/controllers/chat_controller.dart`
- Modify: `lib/features/chat/models/chat_state.dart`
- Modify: `lib/features/chat/services/chat_prompt_builder.dart`
- Test: `test/features/chat/chat_controller_test.dart`

- [ ] Add pending intent state to ChatState.
- [ ] Cancel the intent inference operation when chat is cancelled.
- [ ] Load bounded conversation context and available tool names.
- [ ] Run intent preflight before normal chat or agent routing.
- [ ] Route only validated, authorized action/information/mixed intents to the existing AgentTask path.
- [ ] Preserve pending intent for ambiguous clarification and clear it for rejection or cancellation.
- [ ] Pass pending clarification context into normal chat prompts without granting execution.
- [ ] Add controller tests for action routing, normal chat, malformed output, cancellation, and pending intent lifecycle.
- [ ] Run only `test/features/chat/chat_controller_test.dart`.

### Task 3: Strengthen Agent Continuity and Execution Prompts

**Files:**
- Modify: `lib/core/ai/agent/agent_prompt_builder.dart`
- Test: `test/core/ai/agent/agent_prompt_builder_test.dart`

- [ ] Require semantic clarification and correction-aware understanding.
- [ ] Require previous observations to be verified before success claims.
- [ ] Preserve bounded conversation context and memory guidance.
- [ ] Add prompt tests for mixed/corrected requests and failed/denied observations.
- [ ] Run only `test/core/ai/agent/agent_prompt_builder_test.dart`.

### Task 4: Final Focused Verification

- [ ] Run `dart format --output=none --set-exit-if-changed` on changed Dart files if Dart is available.
- [ ] Run the three focused test files for intent, ChatController, and AgentPromptBuilder.
- [ ] Run `flutter analyze` if Flutter is available.
- [ ] Review `git diff --check` and the complete task diff.
- [ ] Report SDK or environment limitations explicitly.
