import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_prompt_builder.dart';
import 'package:latentspace/core/ai/agent/agent_response.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/filesystem_tools.dart';
import 'package:latentspace/core/ai/agent/tools/tool_reversibility.dart';

class _FakeDomainTool implements AgentTool {
  @override
  String get name => 'create_note';

  @override
  String get description => 'Create a note for the user.';

  @override
  String get risk => ToolRisk.safe;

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
    return const ToolResult({});
  }
}

void main() {
  const withFilesystem = ToolEnvironment(
    capabilities: {ToolCapability.fileSystem},
  );
  const withoutFilesystem = ToolEnvironment();
  const proposal = UnderstandingProposal(
    understanding: 'Read the requested file',
    proposedActions: ['Read notes.txt'],
  );

  final domainTool = _FakeDomainTool();
  final allTools = [...createFilesystemToolRegistry().all, domainTool];

  group('understanding prompt', () {
    test('describes workspace tools when the filesystem is available', () {
      final prompt = const AgentPromptBuilder().buildUnderstandingPrompt(
        userRequest: 'Read notes.txt',
        tools: allTools,
        environment: withFilesystem,
      );

      expect(prompt, contains('on-device personal assistant'));
      expect(prompt, contains('workspace filesystem is available'));
      expect(prompt, contains('read_file'));
      expect(prompt, contains('create_note'));
      expect(prompt, isNot(contains('Filesystem tools are unavailable')));
    });

    test('does not assume a workspace without the filesystem', () {
      final prompt = const AgentPromptBuilder().buildUnderstandingPrompt(
        userRequest: 'What is 2 + 2?',
        tools: [domainTool],
        environment: withoutFilesystem,
      );

      expect(prompt, contains('on-device personal assistant'));
      expect(prompt, isNot(contains('workspace assistant')));
      expect(prompt, isNot(contains('inside the user workspace')));
      expect(prompt, isNot(contains('workspace filesystem is available')));
      expect(prompt, contains('Filesystem tools are unavailable'));
      expect(prompt, contains('create_note'));
      expect(prompt, isNot(contains('read_file')));
    });
  });

  group('execution prompt', () {
    test('describes workspace tools when the filesystem is available', () {
      final prompt = const AgentPromptBuilder().buildExecutionPrompt(
        userRequest: 'Read notes.txt',
        approvedUnderstanding: proposal,
        tools: allTools,
        observations: const [],
        environment: withFilesystem,
      );

      expect(prompt, contains('workspace filesystem is available'));
      expect(prompt, contains('read_file'));
      expect(prompt, contains('create_note'));
      expect(prompt, isNot(contains('Filesystem tools are unavailable')));
      expect(prompt, contains('{"type": "tool_call"'));
      expect(prompt, contains('{"type": "final_answer"'));
    });

    test('does not assume a workspace without the filesystem', () {
      final prompt = const AgentPromptBuilder().buildExecutionPrompt(
        userRequest: 'What is 2 + 2?',
        approvedUnderstanding: proposal,
        tools: [domainTool],
        observations: const [],
        environment: withoutFilesystem,
      );

      expect(prompt, contains('on-device personal assistant'));
      expect(prompt, isNot(contains('workspace assistant')));
      expect(prompt, isNot(contains('inside the user workspace')));
      expect(prompt, isNot(contains('workspace filesystem is available')));
      expect(prompt, contains('Filesystem tools are unavailable'));
      expect(prompt, contains('create_note'));
      expect(prompt, isNot(contains('read_file')));
      expect(prompt, contains('{"type": "tool_call"'));
      expect(prompt, contains('{"type": "final_answer"'));
    });
  });
}
