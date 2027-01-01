import '../agent_status.dart';
import 'agent_tool.dart';

/// Holds the tools exposed to the agent. Rejects duplicate or malformed tools.
class ToolRegistry {
  final Map<String, AgentTool> _tools = {};

  void register(AgentTool tool) {
    _validate(tool);
    if (_tools.containsKey(tool.name)) {
      throw ArgumentError('Duplicate tool name: ${tool.name}');
    }
    _tools[tool.name] = tool;
  }

  AgentTool? find(String name) => _tools[name];

  bool contains(String name) => _tools.containsKey(name);

  /// Returns a registry containing only tools whose [AgentTool.availability]
  /// is satisfied by [environment].
  ToolRegistry availableIn(ToolEnvironment environment) {
    final filtered = ToolRegistry();
    for (final tool in inOrder) {
      if (tool.availability.isSatisfiedBy(environment)) {
        filtered.register(tool);
      }
    }
    return filtered;
  }

  /// Returns a registry without the named tools.
  ///
  /// Used to hide filesystem tools from workspace-free tasks without deleting
  /// the existing filesystem toolset.
  ToolRegistry excluding(Set<String> names) {
    final filtered = ToolRegistry();
    for (final tool in inOrder) {
      if (!names.contains(tool.name)) {
        filtered.register(tool);
      }
    }
    return filtered;
  }

  /// Every tool as registered. The model is shown them in this order.
  Iterable<AgentTool> get inOrder => _tools.values;

  List<AgentTool> get all {
    final tools = _tools.values.toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    return List.unmodifiable(tools);
  }

  void _validate(AgentTool tool) {
    if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(tool.name)) {
      throw ArgumentError('Tool name must be snake_case: "${tool.name}"');
    }
    if (tool.description.trim().isEmpty) {
      throw ArgumentError('Tool "${tool.name}" needs a description');
    }
    if (!ToolRisk.all.contains(tool.risk)) {
      throw ArgumentError(
        'Tool "${tool.name}" has unknown risk "${tool.risk}"',
      );
    }
    if (tool.parameterSchema['type'] != 'object') {
      throw ArgumentError('Tool "${tool.name}" schema must describe an object');
    }
  }
}
