import '../../../../memory/memory_service.dart';
import '../agent_tool.dart';
import 'correct_memory_tool.dart';
import 'delete_memory_tool.dart';
import 'list_memories_tool.dart';
import 'read_memory_tool.dart';
import 'save_memory_tool.dart';

/// Builds the shared-memory tools currently exposed to the agent.
List<AgentTool> createMemoryTools(MemoryService memoryService) => [
  ListMemoriesTool(memoryService),
  ReadMemoryTool(memoryService),
  SaveMemoryTool(memoryService),
  CorrectMemoryTool(memoryService),
  DeleteMemoryTool(memoryService),
];
