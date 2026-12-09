# AI System Architecture

**Status:** Draft  
**Scope:** Overall AI architecture for LatentSpace

## 1. Purpose

LatentSpace is a local-first AI assistant. Its AI system must support chat, task execution, local models, memory, and app features.

The system must work without cloud AI services in the initial release.

## 2. Main design rules

- Keep AI features modular.
- Keep the inference engine separate from the agent.
- Keep chat conversations separate from agent tasks.
- Require user approval before an agent starts a task.
- Keep tool permissions under user control.
- Store user data locally.
- Never allow AI tools to access the database directly.
- Keep model and memory controls visible to the user.

## 3. Main architecture

### Presentation Layer
Responsible for displaying:
- Chat
- Task understanding and approval
- Task progress
- Permission requests
- Model settings
- Memory settings

### AI Application Layer
Contains:
- **Conversation Manager:** manages chat sessions and messages.
- **Agent Coordinator:** manages agent tasks, approvals, execution, and cancellation.
- **Context Builder:** prepares the information sent to the model.
- **AI Response Handler:** handles model responses and routes them to chat or agent workflows.

### AI Supporting Services
Contains:
- **Memory System:** stores and retrieves user-approved memory.
- **Tool System:** provides approved actions through feature services.
- **Model Manager:** manages available models and runtime state.

### Inference Layer
Contains:
- `InferenceEngine` interface
- Local model runtime implementations
- Token streaming
- Generation cancellation
- Model loading and disposal

### Local Data Layer
Contains:
- Local database
- Imported model files
- User data
- Conversation records
- Agent task history
- Memory records

## 4. Main component responsibilities

### Conversation Manager
Owns chat sessions, messages, message order, and conversation context.

It does not execute agent tools directly.

### Agent Coordinator
Owns task execution and works with the existing `AgentRunner`.

It must preserve:
- Mandatory understanding approval
- Tool permission checks
- Bounded execution
- Cancellation
- Task and event persistence

### Model Manager
Owns model availability and runtime management.

It should support:
- Listing imported models
- Selecting the active model
- Loading and unloading models
- Reporting loading and generation status
- Reporting errors
- Checking model compatibility
- Managing runtime settings

### Context Builder
Prepares model input from:
- Current user message
- Relevant conversation messages
- User-approved memory
- Relevant app data
- Approved task information

It must control context size and avoid sending unrelated private data.

### Tool System
Provides controlled access to app features.

Tools must use approved feature services or application interfaces. They must not access database tables or DAOs directly.

## 5. Important boundaries

- The Conversation Manager must not own agent execution.
- The Agent Coordinator must not own chat history.
- The Model Manager must not own conversation or task logic.
- The inference engine must not own permanent conversation history.
- Tools must not bypass permission checks.
- Memory retrieval must respect user controls and privacy rules.

## 6. Existing implementation

The current implementation already includes:
- `InferenceEngine` abstraction
- LiteRT-LM Android integration
- `AgentRunner`
- Understanding approval
- Tool registry and execution
- Tool permission policy
- Task, event, and tool-call persistence
- Agent task UI and history

These existing parts should be extended where possible, not replaced without a clear reason.

## 7. Open design questions

The following must be reviewed before implementation:
- Exact Conversation Manager interfaces
- Exact Model Manager interfaces
- Shared context data structures
- Memory service interfaces
- Tool-to-feature service contracts
- Data ownership and storage boundaries

The Data and UI audit reports are required before these shared contracts are finalized.
