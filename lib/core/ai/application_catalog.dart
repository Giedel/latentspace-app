class ApplicationPageRecord {
  const ApplicationPageRecord({
    required this.id,
    required this.label,
    required this.purpose,
  });

  final String id;
  final String label;
  final String purpose;
}

class ApplicationCatalog {
  ApplicationCatalog()
    : pages = const [
        ApplicationPageRecord(
          id: 'home',
          label: 'Home',
          purpose: 'Review attention items and start tasks',
        ),
        ApplicationPageRecord(
          id: 'planner',
          label: 'Planner',
          purpose: 'Manage events, reminders, and todos',
        ),
        ApplicationPageRecord(
          id: 'library',
          label: 'Library',
          purpose: 'Browse and edit personal notes',
        ),
        ApplicationPageRecord(
          id: 'finances',
          label: 'Finances',
          purpose: 'Review budgets, categories, and transactions',
        ),
        ApplicationPageRecord(
          id: 'history',
          label: 'History',
          purpose: 'Review tasks, activity, and recovery state',
        ),
        ApplicationPageRecord(
          id: 'memory',
          label: 'Shared Memory',
          purpose: 'Review and manage remembered personal facts',
        ),
        ApplicationPageRecord(
          id: 'settings',
          label: 'Settings',
          purpose: 'Configure app appearance and permissions',
        ),
        ApplicationPageRecord(
          id: 'model_setup',
          label: 'Model Setup',
          purpose: 'Download and configure the local model',
        ),
        ApplicationPageRecord(
          id: 'about',
          label: 'About',
          purpose: 'Review app information',
        ),
        ApplicationPageRecord(
          id: 'ai_runtime_test',
          label: 'AI Runtime Test',
          purpose: 'Inspect local runtime behavior',
        ),
        ApplicationPageRecord(
          id: 'note_editor',
          label: 'Note Editor',
          purpose: 'Create or edit one note',
        ),
      ];

  final List<ApplicationPageRecord> pages;

  ApplicationPageRecord? byId(String id) {
    for (final page in pages) {
      if (page.id == id) return page;
    }
    return null;
  }
}
