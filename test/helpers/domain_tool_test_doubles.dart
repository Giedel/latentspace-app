import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/tool_reversibility.dart';
import 'package:latentspace/core/ai/application_knowledge/application_knowledge_models.dart';

/// In-memory stand-in for a future domain service.
///
/// It records calls and stores the last received value so tests can prove that
/// a tool reaches its service through constructor injection.
class FakeDomainService {
  FakeDomainService({this.storeError, this.beforeStore});

  /// When set, [store] records the call and then throws this error.
  final Object? storeError;

  /// Optional gate awaited after the call is recorded and before it returns.
  ///
  /// Tests use it to hold a call open once the service has started.
  final Future<void> Function()? beforeStore;

  int calls = 0;
  String? lastValue;

  Future<String> store(String value) async {
    calls++;
    lastValue = value;
    final before = beforeStore;
    if (before != null) {
      await before();
    }
    final error = storeError;
    if (error != null) {
      throw error;
    }
    return 'stored:$value';
  }
}

/// Domain tool that depends only on its constructor-injected service.
///
/// The tool declares no environmental capability and does not touch a
/// filesystem, workspace, database, DAO, or repository.
class FakeDomainTool implements AgentTool {
  FakeDomainTool(
    this.service, {
    this.risk = ToolRisk.safe,
    this.availability = const ToolAvailability(),
    this.executionError,
    this.beforeExecute,
  });

  final FakeDomainService service;

  /// Declared risk level, so the permission matrix can exercise every one.
  @override
  final String risk;

  /// Environmental requirements; defaults to needing nothing.
  @override
  final ToolAvailability availability;

  /// Test double: it stores values only in memory, so it has no durable
  /// side effects to reverse.
  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.notes,
    ToolOperation.read,
    RepeatEffect.reads,
  );

  @override
  ToolReversibility get reversibility => ToolReversibility.noSideEffects;

  /// When set, [execute] throws this error instead of storing a value.
  final Object? executionError;

  /// Optional gate awaited before the tool does any work.
  ///
  /// Tests use it to hold a call open while they request cancellation.
  final Future<void> Function()? beforeExecute;

  /// Whether the last call received a filesystem in its [ToolContext].
  ///
  /// Null until the tool has executed.
  bool? sawFileSystem;

  @override
  String get name => 'fake_domain_write';

  @override
  String get description => 'Stores a value through an injected test service.';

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
    final before = beforeExecute;
    if (before != null) {
      await before();
    }
    final error = executionError;
    if (error != null) {
      throw error;
    }
    final value = arguments['value'] as String;
    final stored = await service.store(value);
    return ToolResult({'stored': stored});
  }
}
