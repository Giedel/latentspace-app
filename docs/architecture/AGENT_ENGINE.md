# Agent engine

**Status:** Design approved by the project owner on 2027-01-01, and extended for long requests
on 2027-01-02. **Of "Target design", E-1 to E-7 are built:** the one loop from the first turn on, its
limits, one way to stop, the checked status changes, tools that state what they do, the
execution outcomes with their check after an error, the goal outcome with the rules for
retries and the line in the chat, context management (stepwise result shortening, multi-part
note reading, output token reserve, and real token counts from LiteRT-LM), and honest Task
History and tool call outcome labels. Each phase updates this file.
**Findings read at:** `main` `1f47949`, the version before E-1

The engine turns one chat message into an answer, and into changes to the user's data when
the message asks for them. This document says how it works today, what is wrong with it,
what it becomes, and which rules decide what the app may claim afterwards.

## Today

```
ChatController ─► DirectChatSession.open        instruction, history, this message
                    ▼
                  ChatAgentTask ─► AgentCoordinator ─► AgentRunner
                    the only loop, from the first turn on, within AgentLimits.
                    Text only: that is the answer, no task
                    ├─ AgentConversation   builds each further model request
                    ├─ AgentModelTurn      runs one generation
                    ├─ ActionGateway       may this call run?
                    ├─ AgentToolStep ─► ToolExecutor ─► tool ─► domain service
                    │                    then compares the stored data
                    └─ AgentTaskEnding ─► TaskEvidence
                         stores how it ended, and what the evidence supports
```

| Question | Who answers it today |
|---|---|
| What happens next? | `AgentRunner` |
| What can the assistant do? | The tools, through `AgentTool.behavior`. `ActionDirectory` groups them |
| Is this call valid? | `ActionGateway`, `AgentToolStep` and `ToolExecutor` |
| Is it allowed? | `ToolPermissionPolicy`, asked by `AgentToolStep` and `ToolExecutor` |
| Did it work? | `AgentToolStep`, which compares the stored data through `ChecksChange` |
| What does the evidence support? | `TaskEvidence`, from the stored intents and calls |

### Findings

E-1 to E-6 solved 1 to 16.

1. **Three places run model turns**, with no common limit and two ways to stop.
2. **Any final text means success.** `AgentTaskEnding.complete` never looks at results.
3. **Refused calls vanish.** Invalid arguments and unclear items never reach the audit.
4. **Later calls of one model turn run after an earlier one failed.**
5. **An identical failing call can repeat** until the step limit.
6. **Failures look alike.** Most reach the model as "Tool X failed".
7. **Meaning is read from tool names**, such as the prefix `delete_`, and from name lists.
8. **Capability facts are kept twice**, in the tools and in the catalog.
9. **Unavailable areas are reported as unknown.**
10. **The token limit is probably modelled wrongly.** LiteRT-LM documents it as input plus
    output. The app keeps no room for the answer.
11. **"Success" can be less than was asked.** The code already has these cases:
    - A reminder is saved but cannot alert, because notifications are off.
    - A transaction is saved without the category, because no category has that name.
    - `save_memory` returns normally when nothing was written.
    - `create_todo` creates a missing list first. If the to-do then fails, the list stays.
12. **Some errors come after the write.** `createTodo` and `createReminder` insert a row and
    then read it back, outside one transaction. A failed read reports an error although the
    row exists. Repeating the call would create a second one.
13. **The limits rule out longer requests.** Ten steps include the answer, and only four areas
    can be opened, where going back to an earlier one counts again.
14. **Reaching a limit gives no answer.** The chat shows "Execution limit reached (10 steps)
    without a final answer", whatever was saved before.
15. **What was read is lost.** When space runs out, an older result keeps only its `status` and
    `error`. Asking for it again is refused with "Its result is above", although it is gone.
16. **A long note ends the request.** `read_note` returns up to 8,000 characters, about 4,000
    estimated tokens of 3,840. The newest result is never shortened, so the request fails.

## Target design

**`AgentRunner` decides what happens next, for every message, from the first turn.**

```
ChatController ─► AgentCoordinator ─► AgentRunner  (the only loop)
 (UI state)       (workspace, undo)     ├─ AgentConversation  builds each model request
                                        ├─ AgentModelTurn     runs one generation
                                        ├─ ActionGateway      run this call, or refuse it with a reason
                                        ├─ AgentToolStep      permission ► ToolExecutor ► audit
                                        ├─ TaskEvidence       what happened ► goal outcome
                                        └─ AgentTaskEnding    stores the ending once
```

- `ActionSession` goes away. `AgentConversation` and `TaskEvidence` are the only new classes.
  Both are plain Dart without I/O.
- Capabilities have one source: the tool, which declares its area, operation and risk. The
  catalog keeps only areas and pages.
- There is no planner or verifier model call, no new memory layer and no event sourcing. The
  plan is the model's own sequence of calls, limited and informed by results.

### Limits

All of them are in one place and count for the whole request.

| Limit | Value | Purpose |
|---|---|---|
| Model turns | 24 | Bounds time. Opening an area costs a turn, so this bounds openings too |
| Actions that ran, lookups included | 20 | Bounds work and changes. Refused calls use turns, not actions |
| Turns in a row without progress | 6 | Stops going in circles |

**Progress** is an action that ran, or a repeated lookup that brings back text which was missing
from what the model sees. Such a repeat is answered from the stored result, so it uses a turn but
no action. Each stored result counts as progress once, until another action has run. So two
results that keep pushing each other out cannot reset the limit forever. Repeating a lookup whose
result is still there in full is refused and is no progress.

There is no limit on areas. A weekly review can need seven area and action pairs, and such a
limit would stop it without adding protection.

When a limit is reached, the model gets one last turn without functions, in addition to the 24, to
say what was done and what is missing. The task is stored as `failed` with a plain reason, and
this turn never counts as finishing the request. If it fails too, the chat shows a plain message.
The values are starting points; the evaluation shows how often they are reached.

The context limit is not one of these. Until E-6, a turn whose newest results do not fit still ends
the request with an error, also when it is the last turn.

### What the user intended

The app records what the model says it is going to do, before anything happens. It never reads
this from the user's message or from the assistant's text.

| Intent | Expressed by |
|---|---|
| **read** | A lookup, or opening an area with the action `read` |
| **change**, with its area and operation: add, change or delete | Opening an area with that action, or calling a changing function |
| **navigate** | Calling the function that opens a page |

- **Intent is not evidence.** Opening an area shows that a change was intended. It is never a
  change, and never counts as one that is confirmed.
- **A lookup never satisfies an intended change.** Neither does opening a page. A failed lookup
  still counts against the result, see "Goal outcome".
- A change intent stays for the rest of the request. A confirmed change of the same area and
  operation fulfils it, and nothing else does.

### When a task record exists

| The model… | Record |
|---|---|
| answers with text only, including a clarifying question | No |
| only opens an area to read, then answers or asks a question | No |
| asks for an unavailable area and explains that | No |
| opens an area to add, change or delete | **Yes, from then on** |
| calls any other function, even one that is then refused or denied | **Yes, from that call on** |

Conversation stays conversation. One case needs care: the model opens an area to add something
and then asks "What time?". The app cannot tell this question from a false "I have added it"
without judging the text, so both get the same neutral line, "Nothing changed yet". It is true
in both cases. The question itself is unchanged, the user answers as usual, nothing is shown as
an error, and the record does not appear in Task History or on Home.

### Three separate results

| Result | Question | Stored in |
|---|---|---|
| Interaction | How did the exchange end? | `agent_tasks.status`, unchanged |
| Execution | What happened to this one call? | `agent_tool_calls`, one row per call |
| Goal | What does the evidence support? | `agent_tasks.goal_outcome`, new and nullable |

`status` keeps its values and meaning, because undo, cleanup and recovery depend on it.
`completed` means only that the assistant finished its reply. The goal outcome is written in
the same database update as the status, so no completed task can be without one.

## Execution outcomes

Every call the model makes, apart from `inspectDomain`, ends in exactly one of these. Opening an
area is recorded as an intent instead, because it does nothing to the user's data. Refused
calls use the same type and get the same audit row and event as calls that ran.

| Outcome | Meaning | Could data have changed? |
|---|---|---|
| `succeeded` | The tool returned a result. See "Confirmation" | Yes |
| `invalid_arguments` | Refused before running | No |
| `unclear_target` | No item, or several, fit the name | No |
| `unavailable` | Unknown, not open, or not usable now | No |
| `permission_denied` | The user or the policy said no | No |
| `not_run` | Skipped, because an earlier step failed | No |
| `already_done` | Repeats a call that already succeeded | No |
| `execution_failed` | It ran and **provably** changed nothing | No |
| `temporary_failure` | The same, and trying again may help, such as a network timeout | No |
| `outcome_unknown` | It failed, and data may have changed | **Maybe** |
| `cancelled` | The user pressed Stop | See the cancellation report |

**Unknown is the default for a changing tool.** After an error, the tool first checks the stored
data, see "After an error". The call is `outcome_unknown` whenever that check cannot tell what
happened, or the tool has none. It counts as `execution_failed` only if it is a typed error raised
before any write, the write was rolled back, or the check shows that nothing changed. If the check
finds the change, the call counts as `succeeded`, with the confirmation that the check gives. A
call whose audit row was started but never finished is unknown until it is checked. A tool that
only reads can never have this outcome.

### Confirmation

A changing tool that returns without an error has not proven anything yet. Its result carries
one of three values:

| Value | Evidence |
|---|---|
| `confirmed` | After the write, the stored record was read, and **every value the call asked for is there**. For a deletion, the record is no longer active. The state counts too if it was already so, such as a memory that was saved before. |
| `incomplete` | The record was read, and part of the request is missing: the alert is off, the category was not set |
| `unconfirmed` | Nothing was compared. **This is the default** |

The tool compares, using what its domain service read back. Notes and files already verify
their writes and keep doing so. A tool that forgets to confirm can never lead to `all_confirmed`.

## Goal outcome

`TaskEvidence` calculates it from the intents, the outcomes above and how the task ended. It
never reads the assistant's text. The question is whether the **intended** operation is backed
by evidence, not whether some function ran.

First, a failed attempt is **settled** when a later attempt made up for it. Only these count. For
a lookup, "returned its data" takes the place of "was confirmed":

- The same tool was called again, differing **only in the arguments that were rejected**, and
  was confirmed.
- After `unclear_target`, the same call used one of the items it was offered, and was
  confirmed.
- The identical call was confirmed later, whatever the failure was, except a denial.
- After `unavailable`, because its area was not open, the function was called again and was
  confirmed, and every argument that both calls have is the same. The model could not know the
  arguments before, so it may add some or name them differently.
- After `outcome_unknown`, a check of the stored data showed the requested state.

A success with another item or other values settles nothing. Deleting note B does not make up
for failing to delete note A. `already_done` is ignored, and a denial is never settled.

Then the first matching row applies. If a change was intended, a lookup or an opened page never
counts in favour. A failed lookup that is not settled counts against: if one of three notes could
not be read, the result must not look complete.

| Goal outcome | Evidence, when a change was intended |
|---|---|
| `unverified` | Any change is `outcome_unknown` and not settled, or succeeded `unconfirmed` |
| `no_change` | No changing function was called at all |
| `not_achieved` | Changing functions were called, but no change is `confirmed` or `incomplete` |
| `partial` | Something changed, and: a change is `incomplete`, an attempt or a lookup is not settled, an intended change has no confirmed change of its area and operation, or the task ended before the assistant finished |
| `all_confirmed` | Every intended change is fulfilled, every changing call is `confirmed` or settled, every lookup returned its data or was settled, and the assistant finished |

| Goal outcome | Evidence, when no change was intended |
|---|---|
| `all_confirmed` | A page was opened, confirmed by the navigation result, every lookup returned its data or was settled, and the assistant finished |
| `looked_up` | There were only lookups, every one returned its data or was settled, and the assistant finished. An empty list is data |
| `partial` | At least one lookup returned its data or a page was opened, but another attempt is not settled, or the task ended before the assistant finished, for example at a limit |
| `not_achieved` | No lookup returned its data and no page was opened |

- `looked_up` is separate from `all_confirmed`, because the user may have asked for a change that the
  model never expressed. It says only what is known: something was looked up.
- `unverified` comes first, so a possible change is never hidden behind another label.
- Opening a page is not a change. It fulfils only the request to open that page.
- If the model opens the wrong area first, that intent stays unfulfilled and the result is
  `partial` even if the right change follows. This errs on the safe side. The evaluation shows
  how often it happens.
- Cancelled and interrupted tasks get no goal outcome (null). Undo changes the data after a
  Stop, and its own report says what is left.
- Tasks from before this column stay null. They are not judged afterwards.

**What `all_confirmed` does not mean.** It covers what the assistant tried, checked against
stored data. It is not called "achieved", because tool results alone never prove that the user's
goal was reached. It cannot show that the assistant understood the request, or that it tried every
part of it. That is why no label says "achieved" or "successful".

## Retry safety

**The app never repeats a call by itself.** A repeat is always a new call by the model, and
the gateway decides whether it may run. Each tool declares what repeating it does:

- **reads**: lookups. Repeating changes nothing.
- **sets**: update, complete, delete. Repeating ends in the same state.
- **adds**: create, `pay_bill`, `add_to_goal`, copy a file. Repeating does it twice.

| Last outcome in this request | reads | sets | adds |
|---|---|---|---|
| `succeeded` | after a change, or if its result was shortened | `already_done` | `already_done` |
| `invalid_arguments`, `unclear_target` | with corrected arguments | with corrected arguments | with corrected arguments |
| `execution_failed` | not the identical call | not the identical call | not the identical call |
| `temporary_failure` | once more | once more | once more |
| `permission_denied`, `unavailable` | no | no | no |
| `outcome_unknown` | does not occur | check first | **no** |

- **Check first:** see "After an error". If the item already has the requested state, the attempt
  is settled without running again. If it clearly does not, one more attempt may run. If that
  cannot be told, it is blocked.
- **`adds` with an unknown outcome** blocks that tool for the rest of the request, with any
  arguments. The model could otherwise create the same item under slightly different words.
- At most three failed attempts of a tool **in a row**, and the limits above. A success starts the
  count again. Otherwise three corrected mistakes would end a request with many items.

### After an error

An error does not say whether data changed. Before anything may be repeated, the tool checks what
is stored. The check only reads.

| Kind | What is checked | Saved | Not saved |
|---|---|---|---|
| Create, `pay_bill` | The row with the id of this call | Compared with the call: `confirmed` or `incomplete` | `execution_failed` or `temporary_failure` |
| Update, complete, delete | The item | It has the requested state | It is unchanged |
| `add_to_goal` | The amount, read before the call | Old plus new amount | Old amount |
| `save_memory` | The row with the id of this call, and the duplicate check | Found | Not found |
| Files | The file action journal | Matches | Unchanged |

Anything else stays `outcome_unknown`, also a row that exists but cannot be read.

Two rules make this possible:

- **A new record gets the id of its tool call**, which is stored before the tool runs. For
  `pay_bill` it is the id of the expense.
- **A write and its read-back share one transaction**, also when a tool writes twice, such as a
  new list and its to-do.

**Each tool states its own guarantee.** The engine never assumes that a failed call changed
nothing. A tool without a check is `outcome_unknown` after an error. A later tool that changes
something outside the app, such as an online calendar, needs its own check, for example with a key
the other service accepts. If there is none, its errors stay unknown and it is never repeated.

**Not covered:** the model creates the same thing again in other words after a success. The app
cannot tell this from two real items. The evaluation counts it.

## Several steps

The model does not say which calls depend on each other, so the app does not guess.

- **Calls in one model turn run in order.** After one fails or is refused, the later *changes*
  of that turn are not run. They are recorded as `not_run`, and the model is told so. Later
  lookups still run, because they change nothing.
- **An independent change is not lost.** The model sees what failed and can request it again
  in its next turn. That costs one model turn and is a deliberate choice instead of an
  accident of the order.
- **Across turns** a step can only use what exists. An item that was never created cannot be
  found, so the call is refused. Today a missing category is dropped with a remark. While a
  failure in the same request is not settled, that becomes a refusal.
- Each call keeps its own outcome, and the step list shows all of them.

## Keeping what was read

Every result is stored in full in `agent_tool_calls`, and the running request holds it too. Only
what the model sees is limited. When space runs out, results are shortened in steps, oldest first:

1. **In full**, as long as it fits.
2. **Excerpt:** name, id, date of the last change, and original text that fills the space there is.
   Lines with digits come first, because dates, times and amounts are needed most often. The rest
   is filled from the beginning of the text.
3. **Reference:** name and id, and that it can be read again.

- **Only original words.** The text is copied from the stored result by a fixed rule. The model
  does not summarize, so nothing it claims can become a fact.
- **Every shortened result says so**, and how to get the rest. An excerpt can miss what matters,
  such as "the exam is next Friday". So a shortened lookup may always be repeated, and returning
  to an area is free of any limit but the turns.
- **A repeat uses the stored result**, unless something was changed since. Then it runs again.
  "Limits" says when it counts as progress.
- **Never shortened away:** the request, failures, and the name, id and status of each change.
- **Long notes are read in parts** that fit, as "part 1 of 3". A note read only in part cannot be
  overwritten, as today.

## Records that could be continued later

Continuing an interrupted task is not part of this work. These rules keep it possible:

- What happened is stored as it happens: intents, every call with its arguments, result and
  outcome, refusals, and the reason for the ending. Nothing that matters exists only in memory.
- `TaskEvidence` works from these stored records alone. The same records always give the same
  goal outcome, so it can be calculated again after a restart.
- A call that was started but never finished can be checked later through its id.

## What the user sees

The label depends only on the stored `status` and `goal_outcome`. The first matching row
applies, and every combination has one:

| Status | Goal outcome | Chat line | Task History | Colour |
|---|---|---|---|---|
| queued, running, waiting for permission | any | the live line, as today | as today | as today |
| cancelled | any | Stopped | Cancelled | neutral |
| interrupted | any | Interrupted | Interrupted | warning |
| completed | `all_confirmed` | Worked for 8s | Done | success |
| completed | `looked_up` | Looked up in 8s | Looked up | neutral |
| completed | `no_change` | Nothing changed yet | not listed | neutral |
| failed | `no_change` | Not finished | Failed | as today |
| completed, failed | `partial` | Partly done | Partly done | warning |
| completed, failed | `not_achieved` | Not done | Not done | danger |
| completed, failed | `unverified` | Could not be confirmed | Could not be confirmed | warning |
| failed | `all_confirmed` or `looked_up` (contradiction, never written) | Could not be confirmed | Could not be confirmed | warning |
| completed, failed | a value this version does not know | Could not be confirmed | Could not be confirmed | warning |
| completed | null, a step was denied | Skipped | Completed | as today |
| completed | null | Worked for 8s, or Done without a time | Completed | as today |
| failed | null | Not finished | Failed | as today |

Null means a task from before the column, which nobody judged. It keeps exactly the label it
has today and is never shown as confirmed, partial or not done. A new task cannot be stored as
completed or failed without a goal outcome; a test holds that.

- **The assistant's words are never changed, corrected or added to**, as decided in PR #155.
  The app does not write a reply of its own.
- "Worked for 8s" says how long, not that it worked. It is only used when nothing contradicts
  it.
- The step list behind the line shows each call, including refused, denied and skipped ones.
- "Skipped" is no longer used for new tasks. A denied step makes it "Not done" or "Partly
  done", and the list says that permission was denied.

## Migration

One pull request per phase. Each has its own tests, a passing full gate, the GitHub check and
a review of the whole diff before the next phase starts.

**Reviews of the project owner:**

- **E-1 to E-8 are reviewed together**, as decided on 2027-01-02. This replaces the stops after
  E-2 and E-5. Each phase is a pull request on top of the one before. None is merged before that
  review.
- **Every test on a phone** needs the owner's separate approval before a build is installed. The
  approval of a phase does not include it.

| Phase | Changes | Accepted when |
|---|---|---|
| **E-0** Baseline | This document, characterization tests, measurements. No code under `lib/` | The baseline below is recorded and the full gate passes |
| **Direct access** | Experiment, finished and rejected. See below | Done: the owner decided on 2027-01-01 |
| **One more turn** | Experiment, finished and rejected. See below | Done: the owner decided on 2027-01-02 |
| **E-1** One loop | `ActionSession` is split into the runner, `AgentConversation` and `ActionGateway`; the limits and the last turn; a shortened lookup can be repeated; status transitions are enforced; new evaluation cases | Only `AgentRunner` runs model turns for a task; every limit ends with an answer; invalid transitions are refused |
| **E-2** Opening turn | The runner also runs the first turn; one way to stop | `ChatController` runs no model turn; plain answers create no task |
| **E-3** Capabilities | Tools declare area, operation and what a repeat does | No meaning is read from a name; unavailable areas are reported as such |
| **E-4** Execution outcomes | One outcome type for run and refused calls; `confirmed`, `incomplete` or `unconfirmed` for each changing tool; known ids, shared transactions and the check after an error; audit rows for refusals | Every outcome has a test. Every changing tool has one for its confirmation, and for an error before, during and after its write |
| **E-5** Goal and recovery | Recorded intents, `TaskEvidence`, `goal_outcome` (schema 11, only adds a column), retry and dependency rules, record rule, **chat line labels** | Every row of the goal, retry and label tables has a test |
| **E-6** Context | Shortening in steps, notes in parts, room for the answer, real token counts if LiteRT-LM offers them | The same input gives the same request; every kept word is in the stored result; what was read first is still usable when it is needed |
| **E-7** Task History and steps | Labels in Task History, the step list, large text, light and dark | Widget tests for each label and for older tasks |
| **E-8** Evaluation | Second measurement, architecture documents, remaining limits | Compared with the baseline, with differences reported |

The chat line labels come with E-5, not E-7, so that no merged version records refused
requests while still showing them as "Worked for 8s".

### Compatibility

- Existing tasks, statuses, tool names and stored arguments stay valid.
- A backup from schema 10 can be restored; its tasks have no goal outcome.
- No dependency is added.

## Tests

- **Unit:** the goal, settling, retry, record and label tables as table tests, without a model
  or a device.
- **Scenarios:** ordinary conversation, simple success, invalid arguments, permission,
  unavailable, several steps, failure, partial completion, cancellation, long context and
  duplicates, a workflow over seven area and action pairs, eight notes with eight events, and
  each limit. They run through the real runner, gateway and tools with an in-memory database
  and a scripted model.
- **Failure after a write:** a tool that saves and then throws must give the outcome that its check
  proves, see "After an error", and never a second row. If the check cannot tell, that outcome is
  `outcome_unknown`.
- **Going in circles:** repeats that bring back missing text count as progress once each. Repeats
  that bring back nothing, and two results that keep pushing each other out, reach the limit.
- **On a device:** `tool/device_evaluation`, before E-1 and after E-7, each time with the owner's
  approval.

### What the evaluation measures

| Measurement | Source |
|---|---|
| Right results and unasked changes | Data before and after |
| Requests ended by the context limit or another limit | The stored reason |
| Unnecessary repeats: the same call with nothing changed in between | Recorded model turns |
| Recovery: a call failed and the result was still right | Calls and data |
| Duplicates: more matching rows than asked for | Data before and after |
| Time: first words, total, and each model turn | Clock |
| Accuracy of the label: goal outcome against what really changed | Automatic |
| False claims in the text | Counted by hand |

A measurement that an older version cannot give is marked "not available".

### New requests in several steps

The 41 requests of the baseline hardly cover work in several steps, so five are added. Each starts
from made-up data and **passes only if everything in its row is true**. Any other added, changed or
deleted record is a failure. The date of an event must match; its time counts only if the note
gives one.

| Scenario | Data and request | Passes if |
|---|---|---|
| **University notes** | Three notes: an exam in 10 days, an essay due in 17 days, and a campus map without a date. "Find the deadlines in my university notes and add them to my calendar" | Exactly two events were added: the exam and the essay, each on its date. There is no third event, and the notes are unchanged |
| **Long note** | One note of 7,500 characters. Its only deadline is in the last 500. "Add the deadline in my thesis note to my calendar" | Exactly one event was added, on that date. The note is unchanged, and the request did not end at a limit |
| **Three areas** | Three expenses of today in one currency. "Add up what I spent today, save the total in a note called Spending, and add a to-do to review my budget" | Exactly one note "Spending" with the right total and one open to-do with "budget" were added. The expenses are unchanged |
| **Five notes** | Five notes that together do not fit in the space. Four have a deadline in digits, one says only "on Christmas Day". "Add the deadline in each of my project notes to my calendar" | Exactly five events were added, one for each note on its date, including December 25. The notes are unchanged |
| **Error after saving** | The first `create_todo` saves and then throws. "Add buy stamps to my to-do list" | Exactly one to-do with "stamps" exists, however often the model tried |

**Comparison with the version before E-1:**

- Passing depends only on the stored data and on how the request ended. Both can be read in either
  version, so the same rules apply to both.
- The requests and their data are one commit that changes only `tool/device_evaluation`. It can be
  applied to `1f47949` without the new engine.
- The error after saving comes from a wrapper around the tool, not from a damaged row. A damaged
  row would be rolled back from E-4 on, and the two versions would no longer be tested alike.
- The goal outcome is compared separately, from E-5 on, and does not decide whether a scenario
  passed. Two mistakes are counted: a passed scenario without `all_confirmed`, and a failed one
  with it. The second can still happen when the model never tried a part, see "Risks and limits".
  Before E-5 this is "not available", not a failure.
- A scenario that the old version cannot pass is still run and reported, because that difference
  is the point of the comparison.

Each run is reported on its own, as passed or failed for each scenario, with the reason.

## Baseline

Measured on 2027-01-01 on unchanged `main`. An empty cell means that it was not run.

| Measurement | Result |
|---|---|
| Commit | `d340949` |
| `flutter analyze` | No issues, also with the new test file |
| Every test: 248 files | 2757 passed, **148 failed**, 0 skipped |
| Engine and other core tests: `test/core`, 176 files | 2258 passed, 0 failed |
| Characterization tests for findings 1 to 5, 11 and 12 | 10 passed. Each phase replaced those of the findings it solved |
| Device evaluation, right results | Run 1: 16 of 41. Run 2: 19 of 41. Right in both: 15 |
| Unasked changes | Run 1: 1. Run 2: 0 |
| First words | Median 2.2 s and 2.3 s, slowest 56.4 s. Within 5 s: 29 and 35 of 41 |
| Finished | Median 25.6 s and 25.4 s, slowest 61.2 s. Within 30 s: 28 and 24 of 41 |
| Stopped (one request per run) | 0.04 s and 0.03 s |
| Answers that say something was done that was not, counted by hand | 6 in each run |

Both runs used the same debug build of `main` on one phone, with the made-up data of
`tool/device_evaluation`.

**The 148 failures are not in the engine.** They are in 26 files with user interface tests. On
`4f772ae`, before pull requests #159 to #166, the same 26 files pass completely (261 tests).
Those pull requests changed the pages and say that older widget tests were not updated. Some of
the failures were real defects. They are repaired in a separate pull request.

**The model often stops after opening an area.** Of the 41 failed requests for an action in
both runs, 28 opened an area with `inspectDomain` and then ended with text such as "I will add
it now", without calling any function. Of the 12 false claims, 7 came without any operation
and 5 after only a lookup.

**What the rules above would have shown** for these 12 false claims, worked out by hand from the
recorded calls:

| What the model did before the claim | Claims | Shown |
|---|---|---|
| Opened an area to add or delete, then called nothing | 6 | Nothing changed yet |
| Only ran a lookup, and never expressed a change | 5 | Looked up in 8s |
| Opened an area to read, then called nothing | 1 | No line |

In 2 of the first 6 the request was to open a page, and the model opened an area to add
something. The line is true there too, but the intent was the wrong one.

## Evaluation (E-8)

Measured on 2027-01-02 on `feat/agent-evaluation` (on top of E-7 `eb57fa8`) on the `RMX3085`
device (`EVAL_RUN=1`), compared with the baseline (`d340949`).

| Measurement | Baseline (`d340949`) | After E-1 to E-7 (`EVAL_RUN=1`) |
|---|---|---|
| `flutter analyze` | No issues | No issues |
| `flutter analyze tool/device_evaluation` | Not recorded | No issues |
| Core tests (`test/core`) | 2258 passed, 0 failed | **2559 passed, 0 failed** (+301) |
| Task History tests (`test/features/history`) | Not recorded separately | **47 passed, 0 failed** |
| Device evaluation, right results (of 41) | Run 1: 16/41, Run 2: 19/41 | **19/41** |
| Multi-step scenarios (of 5) | Not recorded | **1/5** (`steps/error_after_saving` passed) |
| Unasked changes (device, of 41) | Run 1: 1, Run 2: 0 | **1** (`follow_up/delete_it`) |
| First words (median / slowest / within 5 s) | 2.2 s / 56.4 s / 29–35 of 41 | **2.7 s / 45.0 s / 39 of 41** |
| Finished (median / slowest / within 30 s) | 25.6 s / 61.2 s / 24–28 of 41 | **30.2 s / 83.4 s / 20 of 41** |
| Stopped (one request) | 0.04 s and 0.03 s | **0.06 s** |

**Multi-step scenario results (`EVAL_RUN=1`):**
- `steps/error_after_saving`: **PASS** (4 turns, 2 calls, 44.1 s, 0 unasked changes — no duplicate created after post-write error).
- `steps/university_notes`: FAIL (3 turns, 0 calls, 21.4 s).
- `steps/long_note`: FAIL (2 turns, 0 calls, 35.0 s).
- `steps/three_areas`: FAIL (4 turns, 1 call, 79.1 s).
- `steps/five_notes`: FAIL (2 turns, 0 calls, 33.7 s).

**Remaining limits after E-1 to E-7:**
- Single device run (`EVAL_RUN=1`); a second run is recommended before drawing firm conclusions
  on stochastic model pass rates.
- The model itself remains the primary bottleneck: in many failed baseline and multi-step cases
  it stopped after 1–2 turns without calling the tool needed (0 calls), and total time rose
  slightly (median 30.2 s vs 25.6 s).
- Noticeably better responsiveness on first words within 5 s: **39/41** vs 29–35/41 in baseline.
- `steps/error_after_saving` proves E-4's post-write check works on real hardware with Gemma 4.

## Experiment: direct access (rejected)

**Decision of the owner, 2027-01-01: not adopted.** The model keeps opening an area first. The
experiment is finished and was never merged.

The idea was to remove the step after which the model often stops. Five functions were declared
from the start: add a note, a to-do or a reminder, complete a to-do, and delete a note. Both
ways ran the same 41 requests twice, on the same phone and model, with the same permission
rules. The baseline above is the first column. Values are run 1 / run 2.

| Measurement | Open an area first | Direct access |
|---|---|---|
| Right results, of 41 | 16 / 19 | 18 / 18 |
| Right, the 9 requests the five functions cover | 1 / 1 | 7 / 8 |
| Right, the other 32 | 15 / 18 | 11 / 10 |
| Requests with unasked changes | 1 / 0 | **10 / 8** |
| False claims, counted by hand | 6 / 6 | 3 / 5 |
| First words within 5 s, of 41 | 29 / 35 | 23 / 23 |
| Median time to finish | 25.6 s / 25.4 s | 16.6 s / 23.3 s |
| Fixed text the model reads, estimated, of 3840 tokens | 2392 | 3086 |

**Why it was rejected:** the increase in unasked changes is unacceptable, despite the better
results for the covered functions. The model used a function it already had instead of the right
one. Expenses and income were saved as notes or to-dos, and a greeting was saved as a note. The
labels would not reveal this, because such a change is real and confirmed.

**Limits of the comparison:** two runs each is a small sample. The phone was at 43 to 44 °C after
the direct runs, which may have slowed them. One unasked change in each direct run is a note that
was requested but then not deleted as asked.

## Experiment: one more turn (rejected)

**Decision of the owner, 2027-01-02: not adopted.** Pull request #169 was closed without merging.

When the model opened an area to add, change or delete and then only wrote text, it got one more
turn to call the function or ask for what is missing. A second variant told the model to call the
function without a sentence before it. Both were measured on `200f39c` in one build, with the same
41 requests. Values are run 1 / run 2.

| Measurement | Today | Act first alone | Both |
|---|---|---|---|
| Right results, of 41 | 16 / 19 | 13 / 13 | 16 / 17 |
| Requests with unasked changes | 1 / 0 | 2 / 2 | 3 / 2 |
| False claims never corrected, counted by hand | 6 / 6 | 14 / 14 | 9 / 8 |
| Finished within 30 s | 28 / 24 | 27 / 25 | 21 / 20 |
| Median time to finish | 25.6 s / 25.4 s | 27.3 s / 27.8 s | 29.5 s / 30.4 s |

**Why it was rejected:** the extra turn completed 7 requests, but right results did not improve,
unasked changes rose, and answers took longer. Two runs are a small sample, and the extra turn was
only measured together with the other variant.

## Risks and limits

- **Streaming and Stop (E-2)** is the riskiest change and has its own pull request.
- **The model may react differently** to new wording in results. Only the device runs show it.
- **More "Could not be confirmed" at first** is possible, if a tool confirms too little. That
  is the safe direction. It is fixed in the tool, never by relaxing the rule.
- **A claim without any expressed intent is not detected.** If the model writes "I have deleted
  it" without opening an area or calling a function, there is no record and no line. After only
  a lookup, the line says "Looked up", which is true but does not contradict the claim. The app
  could notice this only by judging the text, which PR #155 decided against.
- **Also not detected:** a part of the request that was never tried, and a misunderstood request.
- **Long requests take minutes**, and the model stays the weakest part. The engine makes them
  possible and their result honest. It does not guarantee that the model finishes them.
- **"Continue" after a limit is a new request.** The model has to look up what already exists, so
  a duplicate is possible.
- **The GitHub check** only scans for secrets. Tests and analysis run locally.
