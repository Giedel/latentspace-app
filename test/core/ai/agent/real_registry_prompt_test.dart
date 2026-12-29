import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_prompt_builder.dart';
import 'package:latentspace/core/ai/agent/agent_response.dart';
import 'package:latentspace/core/ai/agent/attached_text.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/research/research_tool_support.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_engine.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/chat/services/assistant_intent_router.dart';

import '../../../helpers/ready_inference.dart';
import '../../../helpers/test_database.dart';

/// Keeps the prompt and answers nothing useful.
class _RecordingEngine implements InferenceEngine {
  String prompt = '';

  @override
  Future<void> loadModel(String modelPath) async {}

  @override
  Stream<String> generate(String prompt) {
    this.prompt = prompt;
    return Stream.value('{}');
  }

  @override
  Future<void> cancel() async {}

  @override
  Future<void> dispose() async {}
}

/// Prompts with every tool the app really has, which leave little room.
void main() {
  final now = DateTime(2026, 12, 29, 16, 5);
  late List<AgentTool> tools;

  setUp(() {
    final database = createTestDatabase();
    addTearDown(database.close);
    final container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(database)],
    );
    addTearDown(container.dispose);
    tools = container
        .read(toolRegistryProvider)
        .availableIn(const ToolEnvironment())
        .all;
  });

  test('the intent prompt names every tool and today', () async {
    final engine = _RecordingEngine();

    await AssistantIntentRouter.classify(
      inference: readyInferenceCoordinator(engine),
      message: 'Remind me to buy milk tomorrow at 5',
      conversationContext: const [],
      availableTools: tools,
      now: now,
    );

    final block = RegExp(
      r'<available_capabilities>\n(.*)\n</available_capabilities>',
    ).firstMatch(engine.prompt)!.group(1)!;
    final offered = [
      for (final item in jsonDecode(block) as List) (item as List).first,
    ];
    expect(offered, unorderedEquals(tools.map((tool) => tool.name)));
    expect(offered, contains('create_todo'));
    expect(
      engine.prompt,
      contains('Today is Tuesday, December 29, 2026, 4:05 PM.'),
    );
  });

  test('the understanding prompt says what day it is', () {
    final prompt = const AgentPromptBuilder().buildUnderstandingPrompt(
      userRequest: 'Remind me tomorrow at 5',
      tools: tools,
      now: now,
    );

    expect(prompt, contains('Today is Tuesday, December 29, 2026, 4:05 PM.'));
  });

  group('the execution prompt', () {
    AgentStepObservation page(String text) => AgentStepObservation(
      toolName: 'read_webpage',
      arguments: const {'url': 'https://example.com'},
      output: {
        'url': 'https://example.com',
        'content': ResearchToolSupport.wrapUntrustedContent(text),
      },
      isError: false,
    );

    AgentPromptBuildResult build(List<AgentStepObservation> observations) =>
        const AgentPromptBuilder().buildExecutionPromptWithBudget(
          userRequest: 'Read the page and save what matters',
          approvedUnderstanding: const UnderstandingProposal(
            understanding: 'Read a page and save a note',
            proposedActions: ['Read the page', 'Create a note'],
          ),
          tools: tools,
          observations: observations,
          now: now,
        );

    test('has the dates worked out', () {
      final prompt = build(const []).prompt!;

      expect(prompt, contains('Now is Tuesday 2026-12-29T16:05'));
      expect(prompt, contains('Tomorrow 2026-12-30'));
    });

    for (final (name, text) in [
      ('plain', 'word ' * 2000),
      ('multi-byte', '界' * 8000),
    ]) {
      test('gives a long $name page the room that is left', () {
        final result = build([
          for (var i = 0; i < 3; i++)
            AgentStepObservation(
              toolName: 'create_note',
              arguments: const {},
              output: {'id': 'note-$i', 'content': 'x' * 2000},
              isError: false,
            ),
          page(text),
        ]);

        final plan = result.plan!;
        expect(plan.estimatedTokens, lessThanOrEqualTo(plan.budgetTokens));
        final last = plan.text
            .split('\n')
            .lastWhere((line) => line.startsWith('Step 4: '));
        expect(last.length, greaterThan(1000));
        expect(last, contains(ResearchToolSupport.untrustedContentEnd));
        expect(last, contains('this part was not read'));
        for (var i = 0; i < 3; i++) {
          expect(plan.text, contains('"id":"note-$i"'));
        }
      });
    }

    test('gives a page alone far more than 300 characters', () {
      // The tools are only listed by name then, but none is left out.
      final text = build([page('word ' * 2000)]).prompt!;

      final line = text
          .split('\n')
          .lastWhere((line) => line.startsWith('Step 1: '));
      printOnFailure('${line.length}');
      expect(line.length, greaterThan(3000));
      for (final tool in tools) {
        expect(text, contains('- ${tool.name}('));
      }
    });
  });

  test('a long attached file fits beside every tool', () {
    final file = AttachedText.fromBytes(
      'report.txt',
      utf8.encode('The ferry leaves at 9:40. ' * 400),
    );
    expect(file.isCut, isTrue);
    final builder = AgentPromptBuilder();
    final prompts = [
      builder.buildUnderstandingPrompt(
        userRequest: 'Make a to-do list from this',
        tools: tools,
        attachment: file,
        now: now,
      ),
      builder.buildExecutionPrompt(
        userRequest: 'Make a to-do list from this',
        approvedUnderstanding: const UnderstandingProposal(
          understanding: 'Make to-dos from the file',
          proposedActions: ['Create to-dos'],
        ),
        tools: tools,
        observations: const [],
        attachment: file,
        now: now,
      ),
    ];
    for (final prompt in prompts) {
      final shown = 'The ferry leaves at 9:40.'.allMatches(prompt).length;
      printOnFailure('$shown sentences shown');
      expect(shown, greaterThan(20));
      expect(prompt, contains('Only the beginning is shown'));
      expect(prompt, contains(ResearchToolSupport.untrustedContentEnd));
      for (final tool in tools) {
        expect(prompt, contains(tool.name));
      }
    }
  });
}
