import '../../application_knowledge/application_knowledge_catalog.dart';
import '../../application_knowledge/application_knowledge_models.dart';
import '../../runtime/interfaces/inference_turn.dart';
import '../agent_status.dart';
import '../tools/agent_tool.dart';
import '../tools/tool_registry.dart';

/// What the user wants to do in a domain. Declaring only the matching tools
/// keeps the model from re-reading a whole domain, which takes seconds each.
enum DomainAction {
  read,
  add,
  change,
  delete;

  static DomainAction of(AgentTool tool) => switch (tool.risk) {
    ToolRisk.change || ToolRisk.destructive =>
      tool.name.startsWith('delete_')
          ? delete
          : tool.name.startsWith('create_') || tool.name.startsWith('save_')
          ? add
          : change,
    _ => read,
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
          _isLookup(tool) ||
          action == DomainAction.delete && tool.name.startsWith('complete_'))
        tool,
  ];

  bool _isLookup(AgentTool tool) =>
      tool.name.startsWith('list_') || tool.name.startsWith('search_');

  Set<DomainAction> get actions => {
    for (final tool in tools) DomainAction.of(tool),
  };

  /// One line for the system instruction.
  String get summary =>
      '- $name: $purpose Actions: ${tools.map((tool) => tool.name).join(', ')}';
}

/// The domains the model can open, derived from the catalog and the registry.
///
/// Grouping comes from [ApplicationKnowledgeCatalog]; tools, schemas, and
/// availability come from the registry. Nothing is listed by hand.
class ActionDirectory {
  ActionDirectory(ToolRegistry available)
    : domains = List.unmodifiable([
        for (final area in ApplicationKnowledgeCatalog.areas)
          if (_toolsOf(area, available) case final tools when tools.isNotEmpty)
            ActionDomain(
              name: area.id.name,
              purpose: area.purpose,
              limitations: area.limitations,
              tools: tools,
            ),
      ]);

  static const inspectDomain = 'inspectDomain';

  /// Common lookups that are declared without opening a domain, so most
  /// questions about the user's data need no extra step.
  static const _directLookups = {
    'list_upcoming',
    'list_notes',
    'search_notes',
    'list_transactions',
    'list_budgets',
    'summarize_spending',
  };

  late final List<AgentTool> directLookups = [
    for (final domain in domains)
      for (final tool in domain.tools)
        if (_directLookups.contains(tool.name)) tool,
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
    for (final operation in area.operations) ?tools.find(operation.toolName),
  ];
}
