import 'application_knowledge_models.dart';

/// Curated, verified description of the shipped application.
///
/// It holds the areas and pages only. What the assistant can do in an area is
/// declared by its tools. Source code, database rows, secrets, and excluded
/// features are never included.
abstract final class ApplicationKnowledgeCatalog {
  static const List<ApplicationDestination> destinations = [
    ApplicationDestination(
      id: ApplicationDestinationId.home,
      label: 'Home',
      areaId: ApplicationAreaId.home,
      description: 'What needs attention and a summary of today.',
      isPrimaryTab: true,
    ),
    ApplicationDestination(
      id: ApplicationDestinationId.calendar,
      label: 'Calendar',
      areaId: ApplicationAreaId.calendar,
      description:
          'Calendar events, reminders, to-dos, and the upcoming agenda.',
      isPrimaryTab: true,
    ),
    ApplicationDestination(
      id: ApplicationDestinationId.notes,
      label: 'Notes',
      areaId: ApplicationAreaId.notes,
      description:
          'Notes, note search, the note editor, and the memory entry point.',
      isPrimaryTab: true,
    ),
    ApplicationDestination(
      id: ApplicationDestinationId.todos,
      label: 'To-dos',
      areaId: ApplicationAreaId.todos,
      description: 'Open and completed to-dos and their lists.',
      isPrimaryTab: false,
    ),
    ApplicationDestination(
      id: ApplicationDestinationId.finances,
      label: 'Finances',
      areaId: ApplicationAreaId.finances,
      description:
          'Monthly spending summaries, budgets, transactions, and categories.',
      isPrimaryTab: true,
    ),
    ApplicationDestination(
      id: ApplicationDestinationId.settings,
      label: 'Settings',
      areaId: ApplicationAreaId.settings,
      description: 'Permission prompt mode, theme, text size, and About.',
      isPrimaryTab: false,
    ),
    ApplicationDestination(
      id: ApplicationDestinationId.memory,
      label: 'Memory',
      areaId: ApplicationAreaId.memory,
      description: 'Saved memory entries and their tags and sources.',
      isPrimaryTab: false,
    ),
    ApplicationDestination(
      id: ApplicationDestinationId.taskHistory,
      label: 'Assistant activity',
      areaId: ApplicationAreaId.taskHistory,
      description: 'List of past assistant agent tasks.',
      isPrimaryTab: false,
    ),
    ApplicationDestination(
      id: ApplicationDestinationId.taskDetail,
      label: 'Task Detail',
      areaId: ApplicationAreaId.taskDetail,
      description: 'Timeline, tool calls, approval state, and recovery details for one task.',
      isPrimaryTab: false,
      requiresTaskId: true,
    ),
  ];

  static const List<ApplicationArea> areas = [
    ApplicationArea(
      id: ApplicationAreaId.navigation,
      label: 'Navigation',
      purpose: 'Moves between the pages of the app.',
      aliases: ['navigate', 'open page', 'go to', 'screen', 'tab'],
      limitations: [
        'Only known application destinations can be opened.',
        'Navigation does not modify domain data or grant permissions.',
      ],
    ),
    ApplicationArea(
      id: ApplicationAreaId.home,
      label: 'Home',
      purpose: 'Shows the day at a glance and links to task history.',
      aliases: ['today', "today's focus", 'dashboard', 'overview'],
      limitations: ['UI-only: no agent tool reads or changes the Home page.'],
      access: ApplicationAreaAccess.userOnly,
    ),
    ApplicationArea(
      id: ApplicationAreaId.calendar,
      label: 'Calendar',
      purpose: 'Manages events, reminders, and the upcoming agenda.',
      aliases: [
        'events',
        'calendar',
        'planner',
        'reminders',
        'agenda',
        'schedule',
        'upcoming',
      ],
      limitations: ['Deleting an event disables linked active reminders.'],
    ),
    ApplicationArea(
      id: ApplicationAreaId.todos,
      label: 'To-dos',
      purpose: 'Manages to-dos and their lists.',
      aliases: ['todos', 'to-dos', 'tasks', 'checklist'],
      limitations: [
        'Completing or deleting a to-do disables its linked reminders.',
        'Deleting a list keeps its to-dos.',
      ],
    ),
    ApplicationArea(
      id: ApplicationAreaId.notes,
      label: 'Notes',
      purpose: 'Stores and searches notes.',
      aliases: ['notes', 'note', 'library', 'editor', 'write'],
      limitations: [
        'There is no automatic note-to-memory linkage.',
        'The note editor is a UI screen and is not exposed as an agent tool.',
      ],
    ),
    ApplicationArea(
      id: ApplicationAreaId.finances,
      label: 'Finances',
      purpose:
          'Tracks transactions, monthly spending, budgets, and categories.',
      aliases: [
        'finance',
        'money',
        'spending',
        'spend',
        'expense',
        'expenses',
        'transaction',
        'transactions',
        'budget',
        'budgets',
        'category',
        'categories',
        'grocery',
        'groceries',
        'income',
      ],
      limitations: [
        'Deleting a category soft-deletes its active budget and leaves transactions stored as uncategorized.',
        'Only one active budget exists per category.',
      ],
    ),
    ApplicationArea(
      id: ApplicationAreaId.bills,
      label: 'Bills',
      purpose: 'Plans recurring bills, such as rent.',
      aliases: ['bill', 'bills', 'subscription', 'subscriptions', 'rent'],
      limitations: [
        'A bill is a plan: only paying it adds an expense.',
        'The app never sends money.',
      ],
    ),
    ApplicationArea(
      id: ApplicationAreaId.goals,
      label: 'Savings goals',
      purpose: 'Tracks savings goals.',
      aliases: ['goal', 'goals', 'savings', 'saving'],
      limitations: [
        'Adding to a goal is not a transaction and does not change spending.',
      ],
    ),
    ApplicationArea(
      id: ApplicationAreaId.memory,
      label: 'Memory',
      purpose: 'Stores memories that the assistant can recall and correct.',
      aliases: [
        'remember',
        'saved information',
        'memories',
        'recall',
        'preference',
      ],
      limitations: [
        'Sensitive and restricted memories are never returned by agent tools.',
        'Memory links are stored data references and do not prove the target currently exists.',
      ],
    ),
    ApplicationArea(
      id: ApplicationAreaId.settings,
      label: 'Settings',
      purpose: 'Controls permission prompt mode, theme, text size, and app information.',
      aliases: [
        'preferences',
        'theme',
        'text size',
        'permission mode',
        'about',
      ],
      limitations: ['UI-only: no agent tool reads or changes settings.'],
      access: ApplicationAreaAccess.userOnly,
    ),
    ApplicationArea(
      id: ApplicationAreaId.taskHistory,
      label: 'Assistant activity',
      purpose: 'Lists past assistant agent tasks and opens their details.',
      aliases: ['history', 'agent tasks', 'past tasks', 'audit'],
      limitations: ['UI-only: no agent tool lists or controls agent tasks.'],
      access: ApplicationAreaAccess.userOnly,
    ),
    ApplicationArea(
      id: ApplicationAreaId.taskDetail,
      label: 'Task Detail',
      purpose: 'Shows one task timeline, tool calls, approvals, and recovery details.',
      aliases: ['task timeline', 'task details', 'execution history'],
      limitations: [
        'Read-only view; recovery actions require explicit user confirmation in the UI.',
      ],
      access: ApplicationAreaAccess.userOnly,
    ),
    ApplicationArea(
      id: ApplicationAreaId.research,
      label: 'Research',
      purpose: 'Searches and reads public web pages.',
      aliases: ['web search', 'webpage', 'internet', 'online', 'search web'],
      limitations: [
        'There is no dedicated Research page or saved-research browser.',
        'Going online asks the user first and uses bounded results.',
      ],
    ),
    ApplicationArea(
      id: ApplicationAreaId.filesystem,
      label: 'Filesystem',
      purpose:
          'Reads and edits files inside an explicitly enabled task workspace.',
      aliases: [
        'workspace',
        'file',
        'files',
        'folder',
        'directory',
        'document',
      ],
      limitations: [
        'Available only when the task explicitly enables a workspace.',
        'There is no workspace browsing page.',
      ],
    ),
    ApplicationArea(
      id: ApplicationAreaId.projects,
      label: 'Projects',
      purpose: 'Not available in this application.',
      aliases: ['project', 'projects', 'project tasks'],
      limitations: [
        'Projects is unavailable; do not claim it exists or offer project actions.',
      ],
      access: ApplicationAreaAccess.unavailable,
    ),
  ];

  static const List<ApplicationRelationship> relationships = [
    ApplicationRelationship(
      id: 'scheduling_reminders_to_parents',
      areaIds: {ApplicationAreaId.calendar, ApplicationAreaId.todos},
      summary: 'A reminder can reference one active calendar event or one active to-do item; a reminder cannot link to both. Deleting or completing the parent disables its linked active reminders.',
      limitation: 'Do not treat reminders as linked to multiple parents or to standalone reminders as having a parent.',
    ),
    ApplicationRelationship(
      id: 'finance_transactions_and_budgets_to_categories',
      areaIds: {ApplicationAreaId.finances},
      summary: 'Transactions may reference an active category, and budgets belong to an active category with only one active budget per category. Deleting a category soft-deletes its active budget and leaves transactions stored as uncategorized.',
      limitation: 'Do not assume transaction or budget rows are deleted with a category.',
    ),
    ApplicationRelationship(
      id: 'notes_to_memory_source_links',
      areaIds: {ApplicationAreaId.notes, ApplicationAreaId.memory},
      summary: 'A memory entry can record notes as a source type or store a generic link target, but there is no automatic note-to-memory linkage or referential integrity, and memory link management is not an agent tool.',
      limitation: 'No automatic note-to-memory update exists; a generic link target is not verified to exist.',
    ),
    ApplicationRelationship(
      id: 'agent_tasks_to_execution_history',
      areaIds: {ApplicationAreaId.taskHistory, ApplicationAreaId.taskDetail},
      summary: 'An agent task belongs to a conversation and optionally snapshots a workspace label; its events and tool calls form the task execution history. Removing a conversation or workspace nulls the link while preserving task history.',
      limitation: 'Do not claim task history can be edited or controlled through an agent tool.',
    ),
  ];

  static ApplicationArea? areaById(ApplicationAreaId id) {
    for (final area in areas) {
      if (area.id == id) return area;
    }
    return null;
  }

  static ApplicationDestination? destinationById(ApplicationDestinationId id) {
    for (final destination in destinations) {
      if (destination.id == id) return destination;
    }
    return null;
  }
}
