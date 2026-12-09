# AI Conversation Design

**Status:** Draft  
**Scope:** Chat sessions, messages, and model context

## 1. Purpose

This document defines how LatentSpace should manage chat conversations.

Chat and agent tasks are separate parts of the system. A conversation may start an agent task, but the two must not share the same lifecycle.

## 2. Conversation Manager

The Conversation Manager is responsible for:
- Creating conversations
- Listing conversations
- Opening and closing conversations
- Saving messages
- Keeping messages in the correct order
- Managing conversation titles
- Preparing conversation context
- Deleting conversations (soft deletion)

It must not execute tools or manage agent permissions. Normal chat responses must not execute tools directly; only the Agent Coordinator manages agent task execution.

## 3. Message types

The design should support these message roles:

- **User:** messages sent by the user.
- **Assistant:** normal AI replies.
- **System:** internal instructions used to guide model behavior.
- **Tool result:** information returned by an approved tool.

Tool calls and task events should remain linked to their agent task records. They should not be treated as ordinary chat messages without a clear reason.

## 4. Conversation and task relationship

A conversation may start zero or more agent tasks.

Each agent task should have a reference to the conversation that started it, when applicable.

The agent task keeps its own:
- Understanding proposal
- User approval decision
- Tool calls
- Permission decisions
- Execution events
- Final result
- Cancellation state

The conversation keeps its own messages and chat state.

Deleting a conversation must not automatically delete its related agent task audit history. Conversation and task records have separate retention requirements.

The existing History feature remains an audit view for agent tasks. It is not a replacement for chat history.

## 5. Context Builder

The Context Builder prepares the prompt sent to the inference engine.

Possible context sources:
- Current user message
- Recent conversation messages
- Relevant earlier messages
- User-approved memory
- Relevant app data
- Current agent task information

Only information needed for the current request should be included.

## 6. Context size

Local models have limited memory and context capacity.

The Context Builder should:
- Respect the selected model's context limit.
- Reserve space for the expected model response.
- Prioritize recent and relevant messages.
- Avoid sending the full conversation when unnecessary.
- Report when older context must be left out.

The system should not silently claim that the model remembers information that was not included in its context.

## 7. Inference boundary

The `InferenceEngine` should remain a generation interface.

It should not become the owner of permanent chat history.

The current native runtime resets its conversation after generation. Therefore, the Dart application layer must prepare the required context for each generation.

This keeps the agent and chat systems independent of a specific inference runtime.

## 8. Cancellation and errors

The Conversation Manager should handle:
- Generation errors
- Empty model responses
- Interrupted generation
- Model unavailable errors
- Conversation deletion during generation

Agent task cancellation remains under the Agent Coordinator.

## 9. Open design questions

- Whether messages and conversations need new database tables
- Message editing and regeneration behavior
- How to link agent tasks to conversations
- How much conversation history to include
- How to handle context limits for different models
- Whether conversation summaries should be stored
- How conversation deletion affects linked agent task records

The Data and UI audit reports must be reviewed before finalizing storage and UI contracts. 
