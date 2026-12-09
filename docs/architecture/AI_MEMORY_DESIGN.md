# AI Memory Design

**Status:** Draft  
**Scope:** User-controlled AI memory

## 1. Purpose

The Memory System helps LatentSpace use useful information from earlier interactions.

Memory must remain local and under the user's control.

The AI must not silently save every conversation as permanent memory.

## 2. Main rules

- Memory is stored locally.
- Users can view saved memory.
- Users can edit saved memory.
- Users can soft-delete saved memory.
- Users control what the AI remembers.
- Sensitive information must receive extra care.
- Memory must not bypass feature permissions.
- The AI must not treat uncertain information as confirmed fact.

## 3. Memory types

These are proposed categories. Their final storage design depends on the Data Developer's audit.

### User Preferences
Examples:
- Preferred response style
- Preferred units
- Work habits

### User Facts
Information the user wants the AI to remember.

### Conversation Memory
Useful information from earlier conversations.

### Task Memory
Information related to a task or project.

### Feature Data
Information owned by app features, such as notes, reminders, and schedules.

Feature data should remain owned by its feature. The Memory System may retrieve relevant information through approved feature services, but should not copy all feature data into memory.

## 4. Saving memory

Memory may be created through:
- Direct user requests
- User approval of a suggested memory
- Clearly defined settings that the user has enabled

The system should not silently turn every chat message into permanent memory.

Before saving important or sensitive information, the system must follow the required user approval rules.

## 5. Memory retrieval

When answering a request, the Context Builder may request relevant memory.

Memory retrieval should consider:
- Relevance to the current request
- User settings
- Memory category
- Whether the information is still valid
- Whether the information is allowed in the current task

Only relevant memory should be included in model context.

## 6. Memory quality

Each memory record should support clear ownership and management.

The future design should consider:
- Memory source
- Creation date
- Last updated date
- Memory category
- User approval state
- Confidence or verification status, where useful

The AI must not present uncertain memory as a confirmed fact.

## 7. User controls and disabling memory

Users should be able to:
- View all saved memory
- Search memory
- Edit memory
- Soft-delete individual memories or clear all memories (soft delete)
- Restore soft-deleted memories before their retention period expires.
- Turn memory features on or off
- Control which memory categories may be used

### Important distinction: Disabling memory vs. deleting memory

Disabling AI memory is not the same as deleting existing memories.

When memory is disabled:
- Stop using stored AI memories for context.
- Stop creating or updating AI memories.
- Preserve existing memories according to the systemwide retention policy.
- Do not silently delete existing memory records.

Users must retain full control over their stored memories.

## 8. Privacy and security

- Memory must remain local in the initial release.
- Memory must not be sent to cloud AI services.
- Memory access must follow app security rules.
- Sensitive information must not be saved without the required approval.
- Soft-deleting memory marks records as deleted and hides them, preserving them according to the systemwide retention policy. Hard deletion occurs only after the retention period expires.

## 9. Relationship with other systems

- The Conversation Manager requests relevant memory for chat.
- The Agent Coordinator provides task context when needed.
- The Context Builder decides what memory is relevant to a model request.
- The Data layer stores and retrieves memory.
- The UI lets users manage memory.

The Memory System must not directly access database tables.

## 10. Open design questions

- Exact memory categories and database structure
- Memory approval flow
- Memory search and ranking
- Expiration and outdated memory handling
- Duplicate memory detection
- Memory editing and deletion behavior
- How feature data can be used as context
- How memory can be exported or backed up

The Data Developer must propose the storage design. The Project Lead owns AI memory behavior and approval rules. Shared interfaces must be agreed before implementation. 
