/// Immutable models for the verified application-knowledge layer.
///
/// These entries describe what the application actually exposes and what the
/// areas it has. What the assistant can do there is declared by the tools; the
/// registry and permission policy remain the source of truth for execution.
library;

/// A destination the user can view in the application shell.
enum ApplicationDestinationId {
  home,
  calendar,
  notes,
  todos,
  finances,
  settings,
  memory,
  taskHistory,
  taskDetail,
}

/// A shipped application area, feature, or capability grouping.
enum ApplicationAreaId {
  navigation,
  home,
  calendar,
  todos,
  notes,
  finances,
  bills,
  goals,
  memory,
  settings,
  taskHistory,
  taskDetail,
  research,
  filesystem,
  projects,
}

/// Who can use an area.
enum ApplicationAreaAccess {
  /// The assistant too, through the tools that declare this area.
  assistant,

  /// Only the user, on its page.
  userOnly,

  /// Nobody: the app does not have it.
  unavailable,
}

/// One verified navigation destination.
class ApplicationDestination {
  const ApplicationDestination({
    required this.id,
    required this.label,
    required this.areaId,
    required this.description,
    required this.isPrimaryTab,
    this.requiresTaskId = false,
  });

  final ApplicationDestinationId id;
  final String label;
  final ApplicationAreaId areaId;
  final String description;
  final bool isPrimaryTab;
  final bool requiresTaskId;
}

/// One verified application area or feature.
class ApplicationArea {
  const ApplicationArea({
    required this.id,
    required this.label,
    required this.purpose,
    required this.aliases,
    required this.limitations,
    this.access = ApplicationAreaAccess.assistant,
  });

  final ApplicationAreaId id;
  final String label;
  final String purpose;
  final List<String> aliases;
  final List<String> limitations;
  final ApplicationAreaAccess access;
}

/// One cross-feature relationship verified against schema and services.
class ApplicationRelationship {
  const ApplicationRelationship({
    required this.id,
    required this.areaIds,
    required this.summary,
    required this.limitation,
  });

  final String id;
  final Set<ApplicationAreaId> areaIds;
  final String summary;
  final String limitation;
}

/// Bounded, read-only view context passed to prompts.
class ApplicationViewContext {
  const ApplicationViewContext({this.destination, this.taskId});

  /// Null means the current page is not a recognized destination.
  final ApplicationDestinationId? destination;
  final String? taskId;
}
