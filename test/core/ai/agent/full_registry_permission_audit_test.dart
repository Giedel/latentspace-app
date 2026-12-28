import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_runner.dart';
import 'package:latentspace/core/ai/agent/agent_runner_models.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/tools/tool_permissions.dart';
import 'package:latentspace/core/ai/agent/tools/tool_reversibility.dart';
import 'package:latentspace/core/ai/runtime/inference_coordinator.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_engine.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/database/repositories/agent_event_repository.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';
import 'package:latentspace/core/services/service_providers.dart';

import '../../../helpers/test_database.dart';

InferenceCoordinator _readyCoordinator(InferenceEngine engine) {
  final coordinator = InferenceCoordinator(engine);
  unawaited(coordinator.loadModel('test-model'));
  return coordinator;
}

class _ScriptedEngine implements InferenceEngine {
  _ScriptedEngine(this._responses);

  final List<String> _responses;
  int _index = 0;

  @override
  Future<void> loadModel(String modelPath) async {}

  @override
  Stream<String> generate(String prompt) => Stream.value(_responses[_index++]);

  @override
  Future<void> cancel() async {}

  @override
  Future<void> dispose() async {}
}

void main() {
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() {
    db = createTestDatabase();
    container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  test('every production tool has valid unique metadata and matching risk', () {
    final registry = container.read(toolRegistryProvider);
    final tools = registry.all;
    expect(tools, isNotEmpty);

    final seenNames = <String>{};
    for (final tool in tools) {
      expect(
        seenNames.add(tool.name),
        isTrue,
        reason: 'Duplicate tool name: ${tool.name}',
      );
      expect(tool.name.trim(), isNotEmpty);
      expect(tool.description.trim(), isNotEmpty);
      expect(
        ToolRisk.all.contains(tool.risk),
        isTrue,
        reason: 'Invalid risk "${tool.risk}" on ${tool.name}',
      );
      expect(
        tool.parameterSchema['type'],
        'object',
        reason: 'Schema type must be object on ${tool.name}',
      );

      if (tool.reversibility == ToolReversibility.noSideEffects) {
        expect(
          tool.risk == ToolRisk.safe || tool.risk == ToolRisk.external,
          isTrue,
          reason:
              'Read-only tool ${tool.name} should be safe or external, got ${tool.risk}',
        );
      } else {
        expect(
          tool.risk,
          isNot(ToolRisk.safe),
          reason:
              'Mutating tool ${tool.name} (${tool.reversibility.name}) must not be safe',
        );
      }
    }

    // Network/research tools must never be auto-approved as safe.
    for (final name in const ['web_search', 'read_webpage']) {
      final tool = registry.find(name);
      expect(tool, isNotNull, reason: 'Expected $name in production registry');
      expect(tool!.risk, ToolRisk.external);
    }
  });

  test('all PermissionPromptMode policies enforce expected approval gates', () {
    final tools = container.read(toolRegistryProvider).all;

    const askDestructivePolicy = ToolPermissionPolicy(
      autoApproveRiskLevels: {ToolRisk.safe, ToolRisk.change},
    );
    const neverAskPolicy = ToolPermissionPolicy(
      autoApproveRiskLevels: ToolRisk.all,
      explicitApprovalRiskLevels: {},
    );

    for (final tool in tools) {
      // askDestructive: work inside LatentSpace runs, everything else prompts.
      final destructiveDecision = askDestructivePolicy.evaluate(
        risk: tool.risk,
        toolName: tool.name,
      );
      if (tool.risk == ToolRisk.safe || tool.risk == ToolRisk.change) {
        expect(destructiveDecision.allowed, isTrue);
      } else {
        expect(
          destructiveDecision.state,
          ApprovalState.pending,
          reason: 'askDestructive must prompt for ${tool.name} (${tool.risk})',
        );
      }

      expect(
        askDestructivePolicy
            .evaluate(
              risk: tool.risk,
              toolName: tool.name,
              requestedState: ApprovalState.denied,
            )
            .allowed,
        isFalse,
        reason: 'Denied ${tool.name} must never be allowed',
      );

      // neverAsk: matches AgentRunner._policyForMode contract.
      expect(
        neverAskPolicy.evaluate(risk: tool.risk, toolName: tool.name).allowed,
        isTrue,
        reason: 'neverAsk should allow ${tool.name}',
      );
    }
  });

  test(
    'missing approval handler fails safely with zero side effects',
    () async {
      final settings = SettingsRepository(db.settingsDao);
      final note = await container
          .read(notesServiceProvider)
          .createNote(title: 'Kept', content: 'Body');
      await settings.setPermissionPromptMode(
        PermissionPromptMode.askDestructive,
      );

      final runner = AgentRunner(
        inferenceCoordinator: _readyCoordinator(
          _ScriptedEngine([
            jsonEncode({
              'understanding': 'Delete a note',
              'proposed_actions': ['Delete a note'],
            }),
            jsonEncode({
              'type': 'tool_call',
              'tool': 'delete_note',
              'arguments': {'id': note.id},
            }),
            jsonEncode({
              'type': 'final_answer',
              'answer': 'Could not delete note',
            }),
          ]),
        ),
        toolRegistry: container.read(toolRegistryProvider),
        taskRepository: AgentTaskRepository(db.agentTaskDao),
        eventRepository: AgentEventRepository(db.agentEventDao),
        toolCallDao: db.agentToolCallDao,
        settingsRepository: settings,
      );

      final result = await runner.runTask(
        userRequest: 'Delete a note',
        onUnderstandingConfirmation: (_) async =>
            const UnderstandingDecision.approve(),
        // Intentionally omit both onPermissionRequest and onPermissionDecision.
      );

      final notes = await container
          .read(notesServiceProvider)
          .listActiveNotes();
      expect(notes, hasLength(1));
      final call = (await db.agentToolCallDao.getForTask(result.taskId)).single;
      expect(call.approvalState, ApprovalState.denied);
    },
  );

  test('approved destructive action executes once and is audited', () async {
    final settings = SettingsRepository(db.settingsDao);
    final note = await container
        .read(notesServiceProvider)
        .createNote(title: 'Kept', content: 'Body');
    await settings.setPermissionPromptMode(PermissionPromptMode.askDestructive);
    var promptCount = 0;

    final runner = AgentRunner(
      inferenceCoordinator: _readyCoordinator(
        _ScriptedEngine([
          jsonEncode({
            'understanding': 'Delete a note',
            'proposed_actions': ['Delete a note'],
          }),
          jsonEncode({
            'type': 'tool_call',
            'tool': 'delete_note',
            'arguments': {'id': note.id},
          }),
          jsonEncode({'type': 'final_answer', 'answer': 'Deleted'}),
        ]),
      ),
      toolRegistry: container.read(toolRegistryProvider),
      taskRepository: AgentTaskRepository(db.agentTaskDao),
      eventRepository: AgentEventRepository(db.agentEventDao),
      toolCallDao: db.agentToolCallDao,
      settingsRepository: settings,
    );

    final result = await runner.runTask(
      userRequest: 'Delete a note',
      onUnderstandingConfirmation: (_) async =>
          const UnderstandingDecision.approve(),
      onPermissionRequest: (_) async {
        promptCount++;
        return true;
      },
    );

    expect(result.status, AgentTaskStatus.completed);
    expect(promptCount, 1);
    final notes = await container.read(notesServiceProvider).listActiveNotes();
    expect(notes, isEmpty);
    final call = (await db.agentToolCallDao.getForTask(result.taskId)).single;
    expect(call.approvalState, ApprovalState.approved);
  });
}
