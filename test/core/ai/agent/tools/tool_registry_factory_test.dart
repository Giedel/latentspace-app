import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/filesystem_tools.dart';
import 'package:latentspace/core/ai/agent/tools/tool_registry_factory.dart';
import 'package:latentspace/core/ai/agent/tools/tool_reversibility.dart';
import 'package:latentspace/core/ai/application_knowledge/application_knowledge_models.dart';

import '../../../../helpers/domain_tool_test_doubles.dart';

const _filesystemToolNames = [
  'create_file',
  'edit_file',
  'organize_files',
  'read_file',
  'search_files',
];

class _NamedTool implements AgentTool {
  _NamedTool(this.name);

  @override
  final String name;

  @override
  String get description => 'Named stub tool for duplicate-name tests.';

  @override
  String get risk => ToolRisk.safe;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.notes,
    ToolOperation.read,
    RepeatEffect.reads,
  );

  @override
  ToolReversibility get reversibility => ToolReversibility.noSideEffects;

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Map<String, Object?> get parameterSchema => const {
    'type': 'object',
    'properties': <String, Object?>{},
    'additionalProperties': false,
  };

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    return const ToolResult({});
  }
}

void main() {
  group('createAgentToolRegistry', () {
    test('returns the five existing filesystem tools', () {
      final registry = createAgentToolRegistry();

      expect(registry.all.map((tool) => tool.name), _filesystemToolNames);
    });

    test('accepts an explicitly supplied domain tool', () {
      final registry = createAgentToolRegistry(
        domainTools: [FakeDomainTool(FakeDomainService())],
      );

      expect(registry.contains('fake_domain_write'), isTrue);
      expect(registry.all, hasLength(6));
    });

    test('exposes the supplied domain tool for lookup', () {
      final tool = FakeDomainTool(FakeDomainService());
      final registry = createAgentToolRegistry(domainTools: [tool]);

      expect(registry.find('fake_domain_write'), same(tool));
    });

    test('rejects duplicate names instead of replacing tools', () {
      expect(
        () => createAgentToolRegistry(domainTools: [_NamedTool('read_file')]),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('does not mutate a separately created filesystem registry', () {
      final source = createFilesystemToolRegistry();
      final before = source.all.map((tool) => tool.name).toList();

      final combined = createAgentToolRegistry(
        domainTools: [FakeDomainTool(FakeDomainService())],
      );

      expect(identical(combined, source), isFalse);
      expect(source.contains('fake_domain_write'), isFalse);
      expect(source.all.map((tool) => tool.name), before);
      expect(before, _filesystemToolNames);
    });

    test(
      'keeps a capability-free domain tool in a filesystem-free environment',
      () {
        final registry = createAgentToolRegistry(
          domainTools: [FakeDomainTool(FakeDomainService())],
        );

        final filtered = registry.availableIn(const ToolEnvironment());

        expect(filtered.contains('fake_domain_write'), isTrue);
      },
    );

    test('filters filesystem tools without a filesystem capability', () {
      final registry = createAgentToolRegistry();

      final withoutFilesystem = registry.availableIn(const ToolEnvironment());
      expect(withoutFilesystem.all, isEmpty);

      final withFilesystem = registry.availableIn(
        const ToolEnvironment(capabilities: {ToolCapability.fileSystem}),
      );
      expect(withFilesystem.all.map((tool) => tool.name), _filesystemToolNames);
    });
  });
}
