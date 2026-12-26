# DATA-04 — Other Feature Staleness Audit

## Classification

| Feature or provider | Data source | Mechanism | Classification | Result |
|---|---|---|---|---|
| Library / active and detail notes | Notes DAO through NotesService | Typed domain revision invalidates reads | Confirmed remediated | Refreshes on committed Notes changes |
| Planner / agenda | Scheduling DAOs through SchedulingService | Typed domain revision invalidates reads | Confirmed remediated | Refreshes on committed Planner changes |
| Finances / month and categories | Finance DAOs through FinanceService | Typed domain revision invalidates reads | Confirmed remediated | Refreshes on committed Finance changes |
| Shared Memory / list | Memory DAOs through MemoryService | Typed domain revision invalidates reads | Confirmed remediated | Refreshes on committed Memory changes |
| Home / Today's Focus | Agent task repository watch stream | Reactive DAO stream | No gap found | Stream updates task outcomes and attention items |
| History / terminal tasks | Agent task repository watch stream | Reactive DAO stream | No gap found | Task, event, and tool-call providers react to repository writes |
| Chat / conversations | Conversation manager watch stream | Reactive DAO stream | No gap found | Conversation list remains database-backed |
| Settings / theme and text scale | Local Notifier state backed by settings repository | Explicit notifier state | No gap found | Settings mutations update their owning notifier |
| Shell / navigation and overlay | Local navigation state | Explicit Notifier state | No gap found | UI state is not domain persistence |
| AI runtime test / model state | Runtime controller state | Explicit Notifier state | No gap found | Not a mounted data domain mutation |

## Provider Mutation Ownership

- User and agent mutations for Notes, Planner, Finance, and Memory publish through the shared post-commit notifier.
- Agent task and conversation changes use watch streams in their current providers.
- Settings and shell state use their owning Notifiers and do not bypass the domain state they coordinate.
- Filesystem mutations are workspace operations and are not mounted domain-table reads.

## Verification

- Mounted external-mutation tests cover Library, Planner, Finance, and Memory.
- Existing Home, History, and conversation tests cover reactive stream behavior.
- No additional data-staleness task was created because no source-backed confirmed gap was found outside DATA-01 to DATA-03.
