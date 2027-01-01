import '../../application_knowledge/application_knowledge_catalog.dart';
import '../../application_knowledge/application_knowledge_models.dart';
import '../../runtime/interfaces/inference_turn.dart';
import '../tools/agent_tool.dart';
import '../tools/tool_registry.dart';

/// What the user wants to do in a domain. Declaring only the matching tools
/// keeps the model from re-reading a whole domain, which takes seconds each.
enum DomainAction {
  read,
  add,
  change,
  delete;

  static DomainAction of(AgentTool tool) =>
      forOperation(tool.behavior.operation);

  static DomainAction forOperation(ToolOperation operation) =>
      switch (operation) {
        ToolOperation.find ||
        ToolOperation.read ||
        ToolOperation.navigate => read,
        ToolOperation.add => add,
        ToolOperation.change || ToolOperation.complete => change,
        ToolOperation.delete => delete,
      };
}

/// One app area with the tools the model may use in it.
class ActionDomain {
  ActionDomain({
    required this.name,
    required this.purpose,
    required List<String> limitations,
    required List<AgentTool> tools,
  }) : limitations = List.unmodifiable(limitations),
       tools = List.unmodifiable(tools);

  final String name;
  final String purpose;
  final List<String> limitations;
  final List<AgentTool> tools;

  /// Tools to declare for [action]. Lookups are always included, because a
  /// change needs the id of an existing item. Finishing an item is offered for
  /// deleting too, because the model confuses the two.
  List<AgentTool> toolsFor(DomainAction action) => [
    for (final tool in tools)
      if (DomainAction.of(tool) == action ||
          tool.behavior.operation == ToolOperation.find ||
          action == DomainAction.delete &&
              tool.behavior.operation == ToolOperation.complete)
        tool,
  ];

  Set<DomainAction> get actions => {
    for (final tool in tools) DomainAction.of(tool),
  };

  /// One line for the system instruction.
  String get summary =>
      '- $name: $purpose ${tools.map((tool) => tool.name).join(', ')}';
}

/// The domains the model can open, derived from the catalog and the registry.
///
/// The areas come from [ApplicationKnowledgeCatalog]. Each tool says itself
/// which area it belongs to, what it does and what it needs.
class ActionDirectory {
  ActionDirectory(
    this._registry, {
    ToolEnvironment environment = const ToolEnvironment(),
  }) : domains = List.unmodifiable([
         for (final area in ApplicationKnowledgeCatalog.areas)
           if (_toolsOf(area, _registry.availableIn(environment))
               case final tools when tools.isNotEmpty)
             ActionDomain(
               name: area.id.name,
               purpose: area.purpose,
               limitations: area.limitations,
               tools: tools,
             ),
       ]);

  static const inspectDomain = 'inspectDomain';

  final ToolRegistry _registry;

  /// Lookups that are declared without opening a domain.
  late final List<AgentTool> directLookups = [
    for (final domain in domains)
      for (final tool in domain.tools)
        if (tool.behavior.isCommon) tool,
  ];

  final List<ActionDomain> domains;

  /// Names from older conversations, which the model may still repeat.
  static const _formerNames = {'planner': 'calendar', 'library': 'notes'};

  ActionDomain? find(Object? name) {
    final current = _formerNames[name] ?? name;
    for (final domain in domains) {
      if (domain.name == current) return domain;
    }
    return null;
  }

  /// Why an area the app knows cannot be used now, or null if it can or if there
  /// is no such area.
  String? whyUnavailable(Object? name) {
    final area = ApplicationAreaId.values
        .asNameMap()[_formerNames[name] ?? name];
    if (area == null || find(area.name) != null) return null;
    final known = ApplicationKnowledgeCatalog.areaById(area)!;
    return switch (known.access) {
      ApplicationAreaAccess.assistant =>
        '${known.label} cannot be used for this request. '
            '${known.limitations.first}',
      ApplicationAreaAccess.userOnly =>
        'Only the user can use ${known.label}, on its page in the app.',
      ApplicationAreaAccess.unavailable =>
        'This app has no ${known.label.toLowerCase()}.',
    };
  }

  /// The same for a function.
  String? whyToolUnavailable(String toolName) {
    final tool = _registry.find(toolName);
    return tool == null ? null : whyUnavailable(tool.behavior.area.name);
  }

  AgentTool? toolNamed(String name) =>
      ownerOf(name)?.tools.firstWhere((tool) => tool.name == name);

  ActionDomain? ownerOf(String toolName) {
    for (final domain in domains) {
      if (domain.tools.any((tool) => tool.name == toolName)) return domain;
    }
    return null;
  }

  late final InferenceToolDeclaration inspectDeclaration =
      InferenceToolDeclaration(
        name: inspectDomain,
        description:
            'Required first step to add, change, or delete anything. Opens '
            'its functions.',
        parameters: {
          'type': 'object',
          'properties': {
            'domain': {
              'type': 'string',
              'enum': [for (final domain in domains) domain.name],
            },
            'action': {
              'type': 'string',
              'description': 'Marking as done is change; canceling is delete',
              'enum': [for (final action in DomainAction.values) action.name],
            },
          },
          'required': ['domain', 'action'],
        },
      );

  static List<AgentTool> _toolsOf(ApplicationArea area, ToolRegistry tools) => [
    for (final tool in tools.inOrder)
      if (tool.behavior.area == area.id) tool,
  ];
}
