import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/filesystem_tools.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';
import 'package:latentspace/core/ai/agent/tools/tool_executor.dart';
import 'package:latentspace/core/ai/agent/tools/tool_registry.dart';
import 'package:latentspace/core/ai/agent/tools/tool_reversibility.dart';
import 'package:latentspace/core/ai/application_knowledge/application_knowledge_models.dart';

/// A tool from a hypothetical non-filesystem domain.
///
/// It exists only in tests to prove that the general tool environment does not
/// depend on a workspace or on filesystem types.
class _FakeDomainTool implements AgentTool {
  @override
  String get name => 'fake_domain_tool';

  @override
  String get description =>
      'A fake domain tool used to verify tool availability.';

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
  Map<String, Object?> get parameterSchema => {
    'type': 'object',
    'properties': <String, Object?>{},
    'additionalProperties': false,
  };

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    return const ToolResult({'ok': true});
  }
}

void main() {
  group('ToolAvailability', () {
    test(
      'a tool with no requirements is available in an empty environment',
      () {
        const availability = ToolAvailability();

        expect(availability.isSatisfiedBy(const ToolEnvironment()), isTrue);
      },
    );

    test(
      'a declared filesystem requirement needs the filesystem capability',
      () {
        const availability = ToolAvailability(
          requiredCapabilities: {ToolCapability.fileSystem},
        );

        expect(availability.isSatisfiedBy(const ToolEnvironment()), isFalse);
        expect(
          availability.isSatisfiedBy(
            const ToolEnvironment(capabilities: {ToolCapability.fileSystem}),
          ),
          isTrue,
        );
      },
    );
  });

  group('ToolRegistry.availableIn', () {
    late ToolRegistry registry;

    setUp(() {
      registry = createFilesystemToolRegistry()..register(_FakeDomainTool());
    });

    test('every filesystem tool declares the filesystem capability', () {
      for (final tool in createFilesystemToolRegistry().all) {
        expect(
          tool.availability.requiredCapabilities,
          contains(ToolCapability.fileSystem),
          reason: tool.name,
        );
      }
    });

    test('keeps filesystem tools when the filesystem is available', () {
      final available = registry.availableIn(
        const ToolEnvironment(capabilities: {ToolCapability.fileSystem}),
      );

      expect(available.contains('read_file'), isTrue);
      expect(available.contains('fake_domain_tool'), isTrue);
      expect(available.all.length, registry.all.length);
    });

    test('removes filesystem tools when the filesystem is unavailable', () {
      final available = registry.availableIn(const ToolEnvironment());

      expect(available.contains('read_file'), isFalse);
      for (final name in filesystemToolNames) {
        expect(available.contains(name), isFalse, reason: name);
      }
      expect(available.contains('fake_domain_tool'), isTrue);
    });

    test('does not mutate the source registry', () {
      registry.availableIn(const ToolEnvironment());

      expect(registry.contains('read_file'), isTrue);
      expect(registry.contains('fake_domain_tool'), isTrue);
    });
  });

  group('ToolContext', () {
    test('requireFileSystem throws when no filesystem is available', () {
      expect(
        () => const ToolContext().requireFileSystem(),
        throwsA(isA<ToolExecutionException>()),
      );
    });
  });

  group('general tool execution', () {
    test(
      'a tool without environmental requirements runs without a workspace',
      () async {
        final executor = ToolExecutor(
          registry: ToolRegistry()..register(_FakeDomainTool()),
        );

        final result = await executor.execute(
          toolName: 'fake_domain_tool',
          arguments: const {},
          context: const ToolContext(),
        );

        expect(result.toJson(), {'ok': true});
      },
    );
  });
}
