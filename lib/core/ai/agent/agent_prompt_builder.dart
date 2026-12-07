import 'dart:convert';

import 'agent_response.dart';
import 'tools/agent_tool.dart';

/// Record of one completed or failed tool invocation passed back to the model
/// in subsequent steps.
class AgentStepObservation {
  const AgentStepObservation({
    required this.toolName,
    required this.arguments,
    required this.output,
    required this.isError,
  });

  final String toolName;
  final Map<String, Object?> arguments;
  final Map<String, Object?> output;
  final bool isError;
}

/// Builds prompts for the understanding-confirmation and execution phases.
class AgentPromptBuilder {
  const AgentPromptBuilder();

  String buildUnderstandingPrompt({
    required String userRequest,
    required List<AgentTool> tools,
    List<String> userCorrections = const [],
    String? parseErrorFeedback,
  }) {
    final toolLines = tools
        .map((tool) => '- ${tool.name} (${tool.risk}): ${tool.description}')
        .join('\n');

    final buffer = StringBuffer()
      ..writeln('You are an on-device workspace assistant.')
      ..writeln('Explain your understanding of the user request and list the')
      ..writeln('proposed actions before any tool is executed.')
      ..writeln('Respond ONLY with a JSON object matching:')
      ..writeln(
        '{"understanding": "<summary>", "proposed_actions": ["<step 1>", ...], "allowed_tools": ["<tool_name>", ...]}',
      )
      ..writeln()
      ..writeln('Available tools:')
      ..writeln(toolLines)
      ..writeln()
      ..writeln('User request:')
      ..writeln(userRequest);

    if (userCorrections.isNotEmpty) {
      buffer.writeln();
      buffer.writeln('User corrections to incorporate:');
      for (final correction in userCorrections) {
        buffer.writeln('- $correction');
      }
    }

    if (parseErrorFeedback != null && parseErrorFeedback.isNotEmpty) {
      buffer.writeln();
      buffer.writeln('Previous output error: $parseErrorFeedback');
    }

    return buffer.toString();
  }

  String buildExecutionPrompt({
    required String userRequest,
    required UnderstandingProposal approvedUnderstanding,
    List<String> grantedTools = const [],
    required List<AgentTool> tools,
    required List<AgentStepObservation> observations,
    String? parseErrorFeedback,
  }) {
    final toolSpecs = tools
        .map(
          (tool) => {
            'name': tool.name,
            'description': tool.description,
            'risk': tool.risk,
            'parameters': _sanitizeSchema(tool.parameterSchema),
          },
        )
        .toList(growable: false);

    final buffer = StringBuffer()
      ..writeln('You are an on-device workspace assistant executing an')
      ..writeln('approved task inside the user workspace.')
      ..writeln('Stay strictly within the approved task scope.')
      ..writeln('Respond ONLY with a JSON object in one of two formats:')
      ..writeln(
        '1. Tool call: {"type": "tool_call", "tool": "<name>", "arguments": {...}}',
      )
      ..writeln('2. Final answer: {"type": "final_answer", "answer": "<text>"}')
      ..writeln()
      ..writeln('Tools (JSON):')
      ..writeln(jsonEncode(toolSpecs))
      ..writeln()
      ..writeln('User request: $userRequest')
      ..writeln('Approved understanding: ${approvedUnderstanding.understanding}')
      ..writeln(
        'Approved actions: ${jsonEncode(approvedUnderstanding.proposedActions)}',
      );

    if (grantedTools.isNotEmpty) {
      buffer.writeln(
        'Approved tools in scope: ${jsonEncode(grantedTools)}',
      );
    }

    if (observations.isNotEmpty) {
      buffer.writeln();
      buffer.writeln('Previous tool observations:');
      for (var i = 0; i < observations.length; i++) {
        final item = observations[i];
        buffer.writeln(
          'Step ${i + 1}: ${jsonEncode({'tool': item.toolName, 'arguments': item.arguments, 'is_error': item.isError, 'output': item.output})}',
        );
      }
    }

    if (parseErrorFeedback != null && parseErrorFeedback.isNotEmpty) {
      buffer.writeln();
      buffer.writeln('Previous output error: $parseErrorFeedback');
    }

    return buffer.toString();
  }

  /// Strips non-standard validator keys (such as `requiredByOperation`) before
  /// exposing tool schemas in prompts.
  Map<String, Object?> _sanitizeSchema(Map<String, Object?> schema) {
    final copy = Map<String, Object?>.from(schema);
    copy.remove('requiredByOperation');
    return copy;
  }
}
