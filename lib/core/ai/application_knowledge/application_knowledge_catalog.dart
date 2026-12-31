import 'application_knowledge_models.dart';

/// Curated, verified description of the shipped application.
///
/// Tool bindings are cross-checked against the live [ToolRegistry] in tests, so
/// this catalog cannot silently claim an operation that is not exposed. Source
/// code, database rows, secrets, and excluded features are never included.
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

  static final List<ApplicationArea> areas = List.unmodifiable([
    _area(
      id: ApplicationAreaId.navigation,
      label: 'Navigation',
      purpose: 'Moves between the pages of the app.',
      aliases: const ['navigate', 'open page', 'go to', 'screen', 'tab'],
      limitations: const [
        'Only known application destinations can be opened.',
        'Navigation does not modify domain data or grant permissions.',
      ],
      operations: [
        _navigation(
          'open_app_destination',
          'Open a supported application page without editing data.',
        ),
      ],
    ),
    _area(
      id: ApplicationAreaId.home,
      label: 'Home',
      purpose: 'Shows the day at a glance and links to task history.',
      aliases: const ['today', "today's focus", 'dashboard', 'overview'],
      limitations: const [
        'UI-only: no agent tool reads or changes the Home page.',
      ],
      uiOnly: true,
    ),
    _area(
      id: ApplicationAreaId.calendar,
      label: 'Calendar',
      purpose: 'Manages events, reminders, and the upcoming agenda.',
      aliases: const [
        'events',
        'calendar',
        'planner',
        'reminders',
        'agenda',
        'schedule',
        'upcoming',
      ],
      limitations: const [
        'Deleting an event disables linked active reminders.',
      ],
      operations: [
        _read(
          'list_upcoming',
          'List upcoming agenda entries across events, reminders, and to-dos.',
        ),
        _read('read_event', 'Read a calendar event by id.'),
        _read('read_reminder', 'Read a reminder by id.'),
        _write(
          'create_event',
          'Create a calendar event, timed or all-day, with a colour, a place and a reminder.',
        ),
        _write(
          'update_event',
          'Update an existing calendar event, its colour or its reminder.',
        ),
        _askFirst(
          'delete_event',
          'Soft-delete a calendar event and disable linked reminders.',
        ),
        _write(
          'create_reminder',
          'Create a reminder linked to at most one event or to-do.',
        ),
        _write('update_reminder', 'Update an existing reminder.'),
        _askFirst('delete_reminder', 'Delete a reminder.'),
      ],
    ),
    _area(
      id: ApplicationAreaId.todos,
      label: 'To-dos',
      purpose: 'Manages to-dos and their lists.',
      aliases: const ['todos', 'to-dos', 'tasks', 'checklist'],
      limitations: const [
        'Completing or deleting a to-do disables its linked reminders.',
        'Deleting a list keeps its to-dos.',
      ],
      operations: [
        _read('list_todos', 'List to-dos, of one list or of all.'),
        _read('read_todo', 'Read a to-do item by id.'),
        _write(
          'create_todo',
          'Create a to-do item without a due date or with one.',
        ),
        _write('update_todo', 'Update an existing to-do item.'),
        _askFirst(
          'delete_todo',
          'Soft-delete a to-do item and disable linked reminders.',
        ),
        _write(
          'complete_todo',
          'Mark a to-do item complete and disable linked reminders.',
        ),
        _write('create_todo_list', 'Create a to-do list.'),
        _write('rename_todo_list', 'Rename a to-do list.'),
        _askFirst(
          'delete_todo_list',
          'Delete a to-do list and keep its to-dos.',
        ),
      ],
    ),
    _area(
      id: ApplicationAreaId.notes,
      label: 'Notes',
      purpose: 'Stores and searches notes.',
      aliases: const ['notes', 'note', 'library', 'editor', 'write'],
      limitations: const [
        'There is no automatic note-to-memory linkage.',
        'The note editor is a UI screen and is not exposed as an agent tool.',
      ],
      operations: [
        _read('list_notes', 'List notes with bounded summaries.'),
        _read('search_notes', 'Search notes by text query.'),
        _read('read_note', 'Read one note by id.'),
        _write('create_note', 'Create a note.'),
        _write('update_note', 'Update an existing note.'),
        _askFirst('delete_note', 'Soft-delete a note.'),
      ],
    ),
    _area(
      id: ApplicationAreaId.finances,
      label: 'Finances',
      purpose:
          'Tracks transactions, monthly spending, budgets, and categories.',
      aliases: const [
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
      limitations: const [
        'Deleting a category soft-deletes its active budget and leaves transactions stored as uncategorized.',
        'Only one active budget exists per category.',
      ],
      operations: [
        _read('list_finance_categories', 'List active finance categories.'),
        _read('list_transactions', 'List transactions with optional filters.'),
        _read('list_budgets', 'List active budgets.'),
        _read('summarize_spending', 'Summarize spending for a month.'),
        _write('create_category', 'Create a finance category.'),
        _write('update_category', 'Rename an active finance category.'),
        _askFirst(
          'delete_category',
          'Soft-delete a category and its active budget.',
        ),
        _write(
          'create_transaction',
          'Create a transaction, optionally under an active category.',
        ),
        _write('update_transaction', 'Update an existing transaction.'),
        _askFirst('delete_transaction', 'Soft-delete a transaction.'),
        _write('create_budget', 'Create an active budget for a category.'),
        _write('update_budget', 'Update an existing budget.'),
        _askFirst('delete_budget', 'Delete an active budget.'),
      ],
    ),
    _area(
      id: ApplicationAreaId.bills,
      label: 'Bills',
      purpose: 'Plans recurring bills, such as rent.',
      aliases: const ['bill', 'bills', 'subscription', 'subscriptions', 'rent'],
      limitations: const [
        'A bill is a plan: only paying it adds an expense.',
        'The app never sends money.',
      ],
      operations: [
        _read('list_bills', 'List recurring bills, soonest due first.'),
        _write('create_bill', 'Create a recurring bill.'),
        _write('update_bill', 'Update a recurring bill.'),
        _write('pay_bill', 'Record a payment and move the due date on.'),
        _askFirst('delete_bill', 'Soft-delete a recurring bill.'),
      ],
    ),
    _area(
      id: ApplicationAreaId.goals,
      label: 'Savings goals',
      purpose: 'Tracks savings goals.',
      aliases: const ['goal', 'goals', 'savings', 'saving'],
      limitations: const [
        'Adding to a goal is not a transaction and does not change spending.',
      ],
      operations: [
        _read('list_goals', 'List savings goals with their progress.'),
        _write('create_goal', 'Create a savings goal.'),
        _write('update_goal', 'Update a savings goal.'),
        _write('add_to_goal', 'Add money to a goal or take some out.'),
        _askFirst('delete_goal', 'Soft-delete a savings goal.'),
      ],
    ),
    _area(
      id: ApplicationAreaId.memory,
      label: 'Memory',
      purpose: 'Stores memories that the assistant can recall and correct.',
      aliases: const [
        'remember',
        'saved information',
        'memories',
        'recall',
        'preference',
      ],
      limitations: const [
        'Sensitive and restricted memories are never returned by agent tools.',
        'Memory links are stored data references and do not prove the target currently exists.',
      ],
      operations: [
        _read('list_memories', 'List active normal-sensitivity memories.'),
        _read('read_memory', 'Read one active memory by id.'),
        _write('save_memory', 'Save a new memory.'),
        _write(
          'correct_memory',
          'Correct an existing memory and create a revision.',
        ),
        _askFirst('delete_memory', 'Soft-delete a memory.'),
      ],
    ),
    _area(
      id: ApplicationAreaId.settings,
      label: 'Settings',
      purpose: 'Controls permission prompt mode, theme, text size, and app information.',
      aliases: const [
        'preferences',
        'theme',
        'text size',
        'permission mode',
        'about',
      ],
      limitations: const ['UI-only: no agent tool reads or changes settings.'],
      uiOnly: true,
    ),
    _area(
      id: ApplicationAreaId.taskHistory,
      label: 'Assistant activity',
      purpose: 'Lists past assistant agent tasks and opens their details.',
      aliases: const ['history', 'agent tasks', 'past tasks', 'audit'],
      limitations: const [
        'UI-only: no agent tool lists or controls agent tasks.',
      ],
      uiOnly: true,
    ),
    _area(
      id: ApplicationAreaId.taskDetail,
      label: 'Task Detail',
      purpose: 'Shows one task timeline, tool calls, approvals, and recovery details.',
      aliases: const ['task timeline', 'task details', 'execution history'],
      limitations: const [
        'Read-only view; recovery actions require explicit user confirmation in the UI.',
      ],
      uiOnly: true,
    ),
    _area(
      id: ApplicationAreaId.research,
      label: 'Research',
      purpose: 'Searches and reads public web pages.',
      aliases: const [
        'web search',
        'webpage',
        'internet',
        'online',
        'search web',
      ],
      limitations: const [
        'There is no dedicated Research page or saved-research browser.',
        'Going online asks the user first and uses bounded results.',
      ],
      operations: [
        _external('web_search', 'Search the public web for a query.'),
        _external('read_webpage', 'Read a public webpage by URL.'),
      ],
    ),
    _area(
      id: ApplicationAreaId.filesystem,
      label: 'Filesystem',
      purpose:
          'Reads and edits files inside an explicitly enabled task workspace.',
      aliases: const [
        'workspace',
        'file',
        'files',
        'folder',
        'directory',
        'document',
      ],
      limitations: const [
        'Available only when the task explicitly enables a workspace.',
        'There is no workspace browsing page.',
      ],
      operations: [
        _read('read_file', 'Read a file inside the workspace sandbox.'),
        _read('search_files', 'Search files inside the workspace sandbox.'),
        _askFirst(
          'create_file',
          'Create a file inside the workspace sandbox.',
          reversible: true,
        ),
        _askFirst(
          'edit_file',
          'Edit a file inside the workspace sandbox.',
          reversible: true,
        ),
        _askFirst(
          'organize_files',
          'Move or organize files inside the workspace sandbox.',
          reversible: true,
        ),
      ],
    ),
    _area(
      id: ApplicationAreaId.projects,
      label: 'Projects',
      purpose: 'Not available in this application.',
      aliases: const ['project', 'projects', 'project tasks'],
      limitations: const [
        'Projects is unavailable; do not claim it exists or offer project actions.',
      ],
      unavailable: true,
    ),
  ]);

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

  static ApplicationArea _area({
    required ApplicationAreaId id,
    required String label,
    required String purpose,
    required List<String> aliases,
    required List<String> limitations,
    List<ApplicationOperation> operations = const [],
    bool uiOnly = false,
    bool unavailable = false,
  }) {
    final kinds = <ApplicationCapabilityKind>{};
    if (unavailable) {
      kinds.add(ApplicationCapabilityKind.unavailableFeature);
    } else {
      kinds.add(ApplicationCapabilityKind.availableFeature);
    }
    if (uiOnly) kinds.add(ApplicationCapabilityKind.uiOnlyFeature);
    if (operations.any((operation) => operation.isRead)) {
      kinds.add(ApplicationCapabilityKind.availableReadOperation);
    }
    if (operations.any((operation) => operation.isWrite)) {
      kinds.add(ApplicationCapabilityKind.availableWriteOperation);
    }
    if (operations.any(
      (operation) => operation.capabilityKinds.contains(
        ApplicationCapabilityKind.availableNavigationOperation,
      ),
    )) {
      kinds.add(ApplicationCapabilityKind.availableNavigationOperation);
    }
    if (operations.any(
      (operation) => operation.capabilityKinds.contains(
        ApplicationCapabilityKind.permissionRequiredOperation,
      ),
    )) {
      kinds.add(ApplicationCapabilityKind.permissionRequiredOperation);
    }
    return ApplicationArea(
      id: id,
      label: label,
      purpose: purpose,
      aliases: List.unmodifiable(aliases),
      limitations: List.unmodifiable(limitations),
      capabilityKinds: Set.unmodifiable(kinds),
      operations: List.unmodifiable(operations),
    );
  }

  static ApplicationOperation _read(String toolName, String description) {
    return ApplicationOperation(
      id: toolName,
      toolName: toolName,
      description: description,
      capabilityKinds: const {ApplicationCapabilityKind.availableReadOperation},
      permissionRequirement: ApplicationPermissionRequirement.standardPolicy,
    );
  }

  /// Adds or edits something inside LatentSpace.
  static ApplicationOperation _write(String toolName, String description) {
    return ApplicationOperation(
      id: toolName,
      toolName: toolName,
      description: description,
      capabilityKinds: const {
        ApplicationCapabilityKind.availableWriteOperation,
      },
      permissionRequirement: ApplicationPermissionRequirement.standardPolicy,
    );
  }

  /// Deletes something, or changes files outside LatentSpace.
  static ApplicationOperation _askFirst(
    String toolName,
    String description, {
    bool reversible = false,
  }) {
    return ApplicationOperation(
      id: toolName,
      toolName: toolName,
      description: description,
      capabilityKinds: {
        ApplicationCapabilityKind.availableWriteOperation,
        ApplicationCapabilityKind.permissionRequiredOperation,
      },
      permissionRequirement:
          ApplicationPermissionRequirement.userApprovalRequired,
      permissionNote: reversible
          ? 'Requires user approval under the default permission mode; reversible when a workspace is enabled.'
          : 'Requires user approval under the default permission mode.',
    );
  }

  static ApplicationOperation _navigation(String toolName, String description) {
    return ApplicationOperation(
      id: toolName,
      toolName: toolName,
      description: description,
      capabilityKinds: const {
        ApplicationCapabilityKind.availableNavigationOperation,
      },
      permissionRequirement: ApplicationPermissionRequirement.standardPolicy,
    );
  }

  static ApplicationOperation _external(String toolName, String description) {
    return ApplicationOperation(
      id: toolName,
      toolName: toolName,
      description: description,
      capabilityKinds: const {
        ApplicationCapabilityKind.availableReadOperation,
        ApplicationCapabilityKind.permissionRequiredOperation,
      },
      permissionRequirement:
          ApplicationPermissionRequirement.internetApprovalRequired,
      permissionNote: 'Asks the user before going online; one approval can cover the request.',
    );
  }
}
