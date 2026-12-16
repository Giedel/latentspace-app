import 'agent_tool.dart';
import 'filesystem_tools.dart';
import 'tool_registry.dart';

/// Builds the app-scoped registry of tools exposed to the agent.
///
/// This is the single composition point for agent tools. The Riverpod provider
/// resolves app-scoped services and passes already-constructed tools here. A
/// tool receives what it needs through its constructor and must never look up
/// providers, repositories, or the database itself.
///
/// Future domain tools are added the same way:
///
///     createAgentToolRegistry(
///       domainTools: [CreateNoteTool(notesService)],
///     );
///
/// Each call builds a fresh filesystem registry, so adding domain tools never
/// mutates a shared source registry. Duplicate names are rejected by
/// [ToolRegistry.register].
ToolRegistry createAgentToolRegistry({List<AgentTool> domainTools = const []}) {
  final registry = createFilesystemToolRegistry();
  for (final tool in domainTools) {
    registry.register(tool);
  }
  return registry;
}
