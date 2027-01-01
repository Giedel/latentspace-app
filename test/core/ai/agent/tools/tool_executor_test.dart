import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/tool_cancellation.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';
import 'package:latentspace/core/ai/agent/tools/tool_executor.dart';
import 'package:latentspace/core/ai/agent/tools/tool_permissions.dart';
import 'package:latentspace/core/ai/agent/tools/tool_registry.dart';
import 'package:latentspace/core/ai/agent/tools/tool_reversibility.dart';
import 'package:latentspace/core/ai/application_knowledge/application_knowledge_models.dart';
import 'package:latentspace/core/filesystem/temp_directory_file_system.dart';

class _EchoTool implements AgentTool {
  @override
  ToolAvailability get availability => const ToolAvailability();

  _EchoTool({
    this.name = 'echo',
    this.risk = ToolRisk.safe,
    this.schema = const {
      'type': 'object',
      'properties': {
        'value': {'type': 'string'},
      },
      'required': ['value'],
      'additionalProperties': false,
    },
    this.error,
  });

  @override
  final String name;

  @override
  final String risk;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.notes,
    ToolOperation.read,
    RepeatEffect.reads,
  );

  @override
  ToolReversibility get reversibility => ToolReversibility.noSideEffects;

  final Map<String, Object?> schema;

  final Object? error;

  int executions = 0;

  @override
  String get description => 'Echo tool for tests';

  @override
  Map<String, Object?> get parameterSchema => schema;

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    executions++;
    if (error != null) {
      throw error!;
    }
    return ToolResult({'echo': arguments['value']});
  }
}

void main() {
  late Directory root;
  late TempDirectoryFileSystem fileSystem;
  late ToolExecutor executor;
  late ToolRegistry registry;
  late ToolContext context;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('latentspace_tool_exec_');
    fileSystem = await TempDirectoryFileSystem.open(root);
    registry = ToolRegistry()..register(_EchoTool());
    executor = ToolExecutor(registry: registry);
    context = ToolContext(fileSystem: fileSystem);
  });

  tearDown(() async {
    if (await root.exists()) {
      await root.delete(recursive: true);
    }
  });

  group('ToolPermissionPolicy', () {
    const policy = ToolPermissionPolicy();

    test('auto-approves safe tools', () {
      final decision = policy.evaluate(risk: ToolRisk.safe);
      expect(decision.allowed, isTrue);
      expect(decision.state, ApprovalState.notRequired);
    });

    test('honors an explicit denial even for safe tools', () {
      final denied = policy.evaluate(
        risk: ToolRisk.safe,
        requestedState: ApprovalState.denied,
      );
      expect(denied.allowed, isFalse);
      expect(denied.state, ApprovalState.denied);
    });

    test('requires approval for destructive tools', () {
      final pending = policy.evaluate(risk: ToolRisk.destructive);
      expect(pending.allowed, isFalse);
      expect(pending.state, ApprovalState.pending);

      final approved = policy.evaluate(
        risk: ToolRisk.destructive,
        requestedState: ApprovalState.approved,
      );
      expect(approved.allowed, isTrue);
      expect(approved.state, ApprovalState.approved);

      final denied = policy.evaluate(
        risk: ToolRisk.destructive,
        requestedState: ApprovalState.denied,
      );
      expect(denied.allowed, isFalse);
      expect(denied.state, ApprovalState.denied);
    });

    test('rejects unknown risk levels', () {
      expect(
        () => policy.evaluate(risk: 'unknown'),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  group('ToolRegistry', () {
    test('finds tools and returns them sorted', () {
      registry.register(_EchoTool(name: 'alpha'));
      registry.register(_EchoTool(name: 'zeta'));

      expect(registry.contains('alpha'), isTrue);
      expect(registry.find('missing'), isNull);
      expect(registry.all.map((tool) => tool.name), ['alpha', 'echo', 'zeta']);
    });

    test('rejects duplicates and malformed tools', () {
      expect(
        () => registry.register(_EchoTool()),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        () => registry.register(_EchoTool(name: 'BadName')),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        () => registry.register(_EchoTool(name: 'bad_risk', risk: 'weird')),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        () => registry.register(
          _EchoTool(name: 'bad_schema', schema: const {'type': 'string'}),
        ),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  group('ToolExecutor', () {
    test('validates and executes a safe tool', () async {
      final result = await executor.execute(
        toolName: 'echo',
        arguments: {'value': 'hello'},
        context: context,
      );
      expect(result.toJson(), {'echo': 'hello'});
    });

    test('rejects unknown tools', () async {
      expect(
        () => executor.execute(
          toolName: 'missing',
          arguments: const {},
          context: context,
        ),
        throwsA(isA<UnknownToolException>()),
      );
    });

    test('refuses to invoke a tool after cancellation', () async {
      final probe = _EchoTool(name: 'probe');
      registry.register(probe);
      final token = ToolCancellation()..cancel();

      await expectLater(
        executor.execute(
          toolName: 'probe',
          arguments: const {'value': 'x'},
          context: ToolContext(cancellation: token),
        ),
        throwsA(isA<ToolCancelledException>()),
      );
      expect(probe.executions, 0);
    });

    test('refuses to invoke a tool after disposal', () async {
      final probe = _EchoTool(name: 'probe');
      registry.register(probe);
      final token = ToolCancellation()..dispose();

      await expectLater(
        executor.execute(
          toolName: 'probe',
          arguments: const {'value': 'x'},
          context: ToolContext(cancellation: token),
        ),
        throwsA(isA<ToolExecutionException>()),
      );
      expect(probe.executions, 0);
    });

    test('rejects invalid arguments before execution', () async {
      expect(
        () => executor.execute(
          toolName: 'echo',
          arguments: const {'value': 1},
          context: context,
        ),
        throwsA(isA<ToolValidationException>()),
      );
    });

    test('enforces permission decisions', () async {
      registry.register(_EchoTool(name: 'remove', risk: ToolRisk.destructive));
      expect(
        () => executor.execute(
          toolName: 'remove',
          arguments: const {'value': 'x'},
          context: context,
        ),
        throwsA(isA<ToolPermissionException>()),
      );
      expect(
        () => executor.execute(
          toolName: 'remove',
          arguments: const {'value': 'x'},
          context: context,
          approvalState: ApprovalState.denied,
        ),
        throwsA(isA<ToolPermissionException>()),
      );

      final result = await executor.execute(
        toolName: 'remove',
        arguments: const {'value': 'x'},
        context: context,
        approvalState: ApprovalState.approved,
      );
      expect(result.toJson(), {'echo': 'x'});
    });

    test(
      'Auto policy still enforces explicit denials and hard blocks',
      () async {
        const autoPolicy = ToolPermissionPolicy(
          autoApproveRiskLevels: ToolRisk.all,
          explicitApprovalRiskLevels: {},
        );
        final autoExecutor = ToolExecutor(
          registry: registry,
          policy: autoPolicy,
        );
        registry.register(
          _EchoTool(name: 'sensitive_echo', risk: ToolRisk.sensitive),
        );

        final result = await autoExecutor.execute(
          toolName: 'sensitive_echo',
          arguments: const {'value': 'x'},
          context: context,
        );
        expect(result.toJson(), {'echo': 'x'});

        expect(
          () => autoExecutor.execute(
            toolName: 'sensitive_echo',
            arguments: const {'value': 'x'},
            context: context,
            approvalState: ApprovalState.denied,
          ),
          throwsA(isA<ToolPermissionException>()),
        );

        registry.register(
          _EchoTool(name: 'external_echo', risk: ToolRisk.external),
        );
        final blockedExecutor = ToolExecutor(
          registry: registry,
          policy: const ToolPermissionPolicy(
            autoApproveRiskLevels: ToolRisk.all,
            explicitApprovalRiskLevels: {},
            blockedRiskLevels: {ToolRisk.external},
          ),
        );
        expect(
          () => blockedExecutor.execute(
            toolName: 'external_echo',
            arguments: const {'value': 'x'},
            context: context,
          ),
          throwsA(isA<ToolPermissionException>()),
        );
      },
    );

    test(
      'evaluates scoped autonomous and task-approved tool grants safely',
      () {
        const policy = ToolPermissionPolicy(
          scopedAutoApproveTools: {'create_file', 'sensitive_probe'},
          taskApprovedTools: {'edit_file', 'sensitive_probe'},
        );

        expect(
          policy.evaluate(risk: ToolRisk.safe, toolName: 'read_file').allowed,
          isTrue,
        );
        expect(
          policy
              .evaluate(risk: ToolRisk.destructive, toolName: 'create_file')
              .allowed,
          isTrue,
        );
        expect(
          policy
              .evaluate(risk: ToolRisk.destructive, toolName: 'edit_file')
              .allowed,
          isTrue,
        );
        expect(
          policy
              .evaluate(risk: ToolRisk.destructive, toolName: 'organize_files')
              .state,
          ApprovalState.pending,
        );
        expect(
          policy
              .evaluate(risk: ToolRisk.sensitive, toolName: 'sensitive_probe')
              .state,
          ApprovalState.pending,
        );
        expect(
          policy.evaluate(risk: ToolRisk.external, toolName: 'web_fetch').state,
          ApprovalState.pending,
        );
      },
    );

    test('explicit approval risk levels can be lifted for Auto mode', () {
      const autoPolicy = ToolPermissionPolicy(
        autoApproveRiskLevels: ToolRisk.all,
        explicitApprovalRiskLevels: {},
      );

      for (final risk in ToolRisk.all) {
        final decision = autoPolicy.evaluate(risk: risk);
        expect(
          decision.state,
          ApprovalState.notRequired,
          reason: '$risk should run without a prompt in Auto mode',
        );
        expect(decision.allowed, isTrue);
      }

      final denied = autoPolicy.evaluate(
        risk: ToolRisk.external,
        requestedState: ApprovalState.denied,
      );
      expect(denied.state, ApprovalState.denied);
      expect(denied.allowed, isFalse);

      const hardBlockedPolicy = ToolPermissionPolicy(
        autoApproveRiskLevels: ToolRisk.all,
        explicitApprovalRiskLevels: {},
        blockedRiskLevels: {ToolRisk.external},
      );
      final blocked = hardBlockedPolicy.evaluate(risk: ToolRisk.external);
      expect(blocked.state, ApprovalState.denied);
      expect(blocked.allowed, isFalse);
    });

    test(
      'asks for sensitive and external tools whatever the auto-approve sets',
      () {
        const permissivePolicy = ToolPermissionPolicy(
          autoApproveRiskLevels: {
            ToolRisk.safe,
            ToolRisk.destructive,
            ToolRisk.sensitive,
            ToolRisk.external,
          },
          scopedAutoApproveTools: {'sensitive_probe', 'external_probe'},
          scopedAutoApproveRiskLevels: {
            ToolRisk.safe,
            ToolRisk.destructive,
            ToolRisk.sensitive,
            ToolRisk.external,
          },
          taskApprovedTools: {'sensitive_probe'},
        );

        final sensitivePending = permissivePolicy.evaluate(
          risk: ToolRisk.sensitive,
          toolName: 'sensitive_probe',
        );
        expect(sensitivePending.state, ApprovalState.pending);
        expect(sensitivePending.allowed, isFalse);

        final externalPending = permissivePolicy.evaluate(
          risk: ToolRisk.external,
          toolName: 'external_probe',
        );
        expect(externalPending.state, ApprovalState.pending);
        expect(externalPending.allowed, isFalse);

        // The user can allow the internet for a whole request.
        expect(
          const ToolPermissionPolicy(taskApprovedTools: {'external_probe'})
              .evaluate(risk: ToolRisk.external, toolName: 'external_probe')
              .allowed,
          isTrue,
        );

        final sensitiveApproved = permissivePolicy.evaluate(
          risk: ToolRisk.sensitive,
          toolName: 'sensitive_probe',
          requestedState: ApprovalState.approved,
        );
        expect(sensitiveApproved.state, ApprovalState.approved);
        expect(sensitiveApproved.allowed, isTrue);

        final externalApproved = permissivePolicy.evaluate(
          risk: ToolRisk.external,
          toolName: 'external_probe',
          requestedState: ApprovalState.approved,
        );
        expect(externalApproved.state, ApprovalState.approved);
        expect(externalApproved.allowed, isTrue);
      },
    );

    test('wraps unexpected errors and preserves tool exceptions', () async {
      registry.register(_EchoTool(name: 'crashes', error: StateError('boom')));
      expect(
        () => executor.execute(
          toolName: 'crashes',
          arguments: const {'value': 'x'},
          context: context,
        ),
        throwsA(isA<ToolExecutionException>()),
      );

      registry.register(
        _EchoTool(
          name: 'fails',
          error: const ToolExecutionException('expected failure'),
        ),
      );
      expect(
        () => executor.execute(
          toolName: 'fails',
          arguments: const {'value': 'x'},
          context: context,
        ),
        throwsA(
          isA<ToolExecutionException>().having(
            (error) => error.message,
            'message',
            'expected failure',
          ),
        ),
      );
    });
  });
}
