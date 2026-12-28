import '../../application_knowledge/application_knowledge_catalog.dart';
import '../../application_knowledge/application_knowledge_models.dart';
import '../../runtime/interfaces/inference_turn.dart';
import '../tools/agent_tool.dart';
import '../tools/tool_registry.dart';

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

  final List<ActionDomain> domains;

  ActionDomain? find(Object? name) {
    for (final domain in domains) {
      if (domain.name == name) return domain;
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
        description: 'Open one app domain to read or change its data.',
        parameters: {
          'type': 'object',
          'properties': {
            'domain': {
              'type': 'string',
              'enum': [for (final domain in domains) domain.name],
            },
          },
          'required': ['domain'],
        },
      );

  static List<AgentTool> _toolsOf(ApplicationArea area, ToolRegistry tools) => [
    for (final operation in area.operations) ?tools.find(operation.toolName),
  ];
}
