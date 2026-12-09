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
- Every agent task requires user approval of the task understanding before execution.
- The existing tool permission system must remain in control of tool execution.
- AI-generated responses cannot grant themselves tool permissions.
- The AI Response Handler cannot approve actions or grant permissions.
- Autonomous mode must not bypass mandatory understanding approval or safety rules.
- Sensitive and external tools must continue to require explicit per-call approval.
- Normal chat responses must not execute tools directly.

## 3. Soft-deletion policy

LatentSpace uses soft deletion by default across the entire application. Hard deletion is allowed only after the applicable data retention period expires.

This policy applies to:
- Conversations and messages.
- Agent tasks and task history.
- Notes.
- Schedules and reminders.
- Finance records.
- AI memories.
- Files and attachments.
- Other user-created data.

Required behavior:
- Normal deletion marks records as deleted instead of immediately removing them.
- Soft-deleted records are hidden from normal screens and searches.
- Data remains stored locally during its retention period.
- Users must be able to review and restore soft-deleted records before permanent deletion.
- Related records and audit history must be handled safely.
- Deleting one record must not accidentally delete unrelated or required audit records.
- Permanent cleanup must account for related files and attachments.

Important distinctions:
- Conversation deletion must not automatically delete agent task audit history.
- Disabling AI memory must not delete existing memories.
- Soft deletion and permanent deletion must be clearly distinguished.

Retention durations, cleanup mechanics, and detailed relationship rules require further agreement with the Data & Platform Developer and the project lead.

## 4. Main architecture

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

## 5. Main component responsibilities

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

### Model Manager (Planned)
The Model Manager will extend existing `ModelDescriptor` and model database components to build a unified model management interface.

It should support:
- Model discovery and registration.
- Model import and storage.
- Selected model management.
- Model loading and unloading.
- Runtime status and error reporting.
- Model compatibility checks.
- Model-related settings.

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

## 6. Important boundaries

- The Conversation Manager must not own agent execution.
- The Agent Coordinator must not own chat history.
- The Model Manager must not own conversation or task logic.
- The inference engine must not own permanent conversation history.
- Tools must not bypass permission checks.
- Memory retrieval must respect user controls and privacy rules.

## 7. Existing implementation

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

## 8. Open design questions

The following must be reviewed before implementation:
- Exact Conversation Manager interfaces
- Exact Model Manager interfaces
- Shared context data structures
- Memory service interfaces
- Tool-to-feature service contracts
- Data ownership and storage boundaries

The Data and UI audit reports are required before these shared contracts are finalized.
