# LatentSpace — Product Vision

What LatentSpace is meant to become. This is direction, not a list of finished features: see
[`README.md`](../README.md) for what works today and
[`PROJECT_MILESTONES.md`](roadmap/PROJECT_MILESTONES.md) for the order of work.

## The idea

One local-first personal assistant for everyday life. It understands a request in normal
language, finds the relevant information, prepares an action, and carries it out with the
user's approval where that matters.

It is not just a chatbot, not an agent platform, and not a coding tool. The agent and its
tools are internal. The user sees one assistant.

It aims to reduce three kinds of fragmentation:

- **Applications:** needing many apps for everyday needs.
- **Information:** personal information scattered across places.
- **Actions:** doing the same thing by hand in several apps.

## Capability areas

**Scheduling and reminders.** Manage events, appointments, tasks and reminders, avoid
forgetting responsibilities, and plan the day.

**Notes and information.** Capture notes in natural language, organize them, and find past
information and conversations again.

**Research and daily assistance.** Search the internet when online, answer everyday
questions, find recipes, prepare grocery lists, and help with plans and decisions.

**Personal finance.** Track funds, expenses and budgets, observe spending habits, and explain
the user's financial situation.

The areas share information instead of working alone. For example:

- "Can I afford a new phone?" uses recorded funds, the budget and recent spending.
- A grocery list can consider the budget, estimate the cost, and record the real expense once
  the user confirms the purchase.

## Principles

1. **One assistant.** Conversation, progress, permission questions, results and errors belong
   in one experience.
2. **Natural interaction.** Users describe what they need. They never need to know tool names
   or internal task types.
3. **User control.** Work inside LatentSpace runs at once. Going online, changing files and
   deleting ask first, in plain words, unless the user chose otherwise.
4. **Honest answers.** Say where important information comes from, for example "You have
   ₱15,000 available based on your recorded expenses and budget." Never report an action that
   did not happen.
5. **Local first.** AI runs on the device. The app stays useful offline for weeks. When
   something needs the internet, it says so instead of failing silently or inventing a result.
6. **The user owns the data.** They can view, edit, delete, export, back up and restore it.
7. **Privacy.** Access is limited to what a task needs. Encryption is intended for stored data
   and for anything sent to a cloud service; the design is not decided.
8. **Cloud is optional.** Basic use never needs an account.

## Memory

LatentSpace should remember what is useful, such as preferences, important details, past
conversations, tasks and habits. Users can view, search, edit and delete what it remembers.

The intended design has four layers:

1. **Original data:** conversations, notes, tasks, expenses and attachments. This stays the
   source of truth.
2. **Organized data:** structured information taken from the originals.
3. **Search indexes:** search by exact words and by meaning.
4. **Active memory:** summaries and facts that help the assistant respond quickly. They never
   replace the originals.

A request loads only the relevant part, never the whole database.

## Later capabilities

- **Attachments** in chat.
- **Voice** input, output and commands.
- **Search by meaning**, in addition to exact words.
- **Cloud synchronization and encrypted backup**, optional and account-based. It combines safe
  changes, keeps both versions when it cannot decide, asks the user about conflicts, and never
  silently drops information. No provider is selected.
- **More platforms.** Only Android is supported today. A platform counts as supported once it
  is implemented and checked on a device.

## What version 1.0 means

Version 1.0 is an Android app that works offline, with:

- the assistant meeting its targets on a phone (see milestone M8);
- notes, planner, finances, memory and web research working reliably;
- backup, export, restore and trash;
- a decision on encryption, made before beta and carried out as decided.

Everything under "Later capabilities" comes after 1.0.
