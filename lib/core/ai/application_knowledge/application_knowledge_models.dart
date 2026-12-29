/// Immutable models for the verified application-knowledge layer.
///
/// These entries describe what the application actually exposes and what the
/// assistant can actually do. They never grant tools or permissions; the
/// registry and permission policy remain the source of truth for execution.
library;

/// A destination the user can view in the application shell.
enum ApplicationDestinationId {
  home,
  planner,
  library,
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
  planner,
  library,
  finances,
  memory,
  settings,
  taskHistory,
  taskDetail,
  research,
  filesystem,
  projects,
}

/// Explicit classification of what an area or operation really is.
enum ApplicationCapabilityKind {
  availableFeature,
  availableReadOperation,
  availableWriteOperation,
  availableNavigationOperation,
  uiOnlyFeature,
  unavailableFeature,
  permissionRequiredOperation,
}

/// How the existing permission policy treats an operation.
enum ApplicationPermissionRequirement {
  /// Allowed by the standard permission policy without extra prompting.
  standardPolicy,

  /// Requires user approval under the default permission mode.
  userApprovalRequired,

  /// Asks before going online; one approval can cover the whole request.
  internetApprovalRequired,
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

/// One capability backed by a registered agent tool.
class ApplicationOperation {
  const ApplicationOperation({
    required this.id,
    required this.toolName,
    required this.description,
    required this.capabilityKinds,
    required this.permissionRequirement,
    this.permissionNote,
  });

  final String id;
  final String toolName;
  final String description;
  final Set<ApplicationCapabilityKind> capabilityKinds;
  final ApplicationPermissionRequirement permissionRequirement;
  final String? permissionNote;

  bool get isRead => capabilityKinds.contains(
    ApplicationCapabilityKind.availableReadOperation,
  );
  bool get isWrite => capabilityKinds.contains(
    ApplicationCapabilityKind.availableWriteOperation,
  );
}

/// One verified application area or feature.
class ApplicationArea {
  const ApplicationArea({
    required this.id,
    required this.label,
    required this.purpose,
    required this.aliases,
    required this.limitations,
    required this.capabilityKinds,
    this.operations = const [],
  });

  final ApplicationAreaId id;
  final String label;
  final String purpose;
  final List<String> aliases;
  final List<String> limitations;
  final Set<ApplicationCapabilityKind> capabilityKinds;
  final List<ApplicationOperation> operations;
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

/// Result of relevance-scoped application-knowledge retrieval.
class ApplicationKnowledgeResult {
  const ApplicationKnowledgeResult({
    required this.areas,
    required this.relationships,
    required this.currentDestination,
    required this.promptText,
    required this.maxChars,
  });

  final List<ApplicationArea> areas;
  final List<ApplicationRelationship> relationships;
  final ApplicationDestination? currentDestination;
  final String promptText;
  final int maxChars;

  bool get hasContent =>
      areas.isNotEmpty ||
      relationships.isNotEmpty ||
      currentDestination != null;
}
