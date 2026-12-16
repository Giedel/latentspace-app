import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';

/// In-memory stand-in for a future domain service.
///
/// It records calls and stores the last received value so tests can prove that
/// a tool reaches its service through constructor injection.
class FakeDomainService {
  int calls = 0;
  String? lastValue;

  Future<String> store(String value) async {
    calls++;
    lastValue = value;
    return 'stored:$value';
  }
}

/// Domain tool that depends only on its constructor-injected service.
///
/// The tool declares no environmental capability and does not touch a
/// filesystem, workspace, database, DAO, or repository.
class FakeDomainTool implements AgentTool {
  FakeDomainTool(this.service);

  final FakeDomainService service;

  /// Whether the last call received a filesystem in its [ToolContext].
  ///
  /// Null until the tool has executed.
  bool? sawFileSystem;

  @override
  String get name => 'fake_domain_write';

  @override
  String get description => 'Stores a value through an injected test service.';

  @override
  String get risk => ToolRisk.safe;

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Map<String, Object?> get parameterSchema => const {
    'type': 'object',
    'properties': {
      'value': {'type': 'string', 'minLength': 1},
    },
    'required': ['value'],
    'additionalProperties': false,
  };

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    sawFileSystem = context.fileSystem != null;
    final value = arguments['value'] as String;
    final stored = await service.store(value);
    return ToolResult({'stored': stored});
  }
}
