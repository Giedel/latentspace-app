import '../../../../research/research_service.dart';
import '../agent_tool.dart';
import 'read_webpage_tool.dart';
import 'web_search_tool.dart';

/// Builds the Research tools currently exposed to the agent.
///
/// A caller that disables internet tools simply passes an empty list to the
/// registry composition point instead of this one.
List<AgentTool> createResearchTools(ResearchService researchService) => [
  WebSearchTool(researchService),
  ReadWebpageTool(researchService),
];
