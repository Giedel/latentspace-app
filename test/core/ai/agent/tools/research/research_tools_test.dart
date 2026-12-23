import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/tools/research/research_tools.dart';
import 'package:latentspace/core/ai/agent/tools/tool_registry.dart';
import 'package:latentspace/core/ai/agent/tools/tool_registry_factory.dart';
import 'package:latentspace/core/ai/agent/tools/tool_reversibility.dart';

import 'research_tool_test_support.dart';

void main() {
  late FakeResearchService service;

  setUp(() => service = FakeResearchService());

  test('exposes the research tools in a stable order', () {
    final tools = createResearchTools(service);

    expect(tools.map((tool) => tool.name), ['web_search', 'read_webpage']);
  });

  test('both tools are external and have no side effects', () {
    for (final tool in createResearchTools(service)) {
      expect(tool.risk, ToolRisk.external, reason: tool.name);
      expect(
        tool.reversibility,
        ToolReversibility.noSideEffects,
        reason: tool.name,
      );
    }
  });

  test('registers next to the built-in tools', () {
    final registry = createAgentToolRegistry(
      domainTools: createResearchTools(service),
    );

    expect(registry.contains('web_search'), isTrue);
    expect(registry.contains('read_webpage'), isTrue);
    expect(registry.contains('read_file'), isTrue);
    expect(registry.all, hasLength(createAgentToolRegistry().all.length + 2));
  });

  test('accepts an empty research list for a disabled preference', () {
    final registry = createAgentToolRegistry(domainTools: const []);

    expect(registry.contains('web_search'), isFalse);
    expect(registry.contains('read_webpage'), isFalse);
  });

  test('the registry rejects a duplicate research tool', () {
    final registry = ToolRegistry()
      ..register(createResearchTools(service).first);

    expect(
      () => registry.register(createResearchTools(service).first),
      throwsArgumentError,
    );
  });
}
