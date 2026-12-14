import 'dart:convert';

/// Raised when the local model emits output that does not match the expected
/// structured JSON contract.
class AgentResponseParseException implements Exception {
  const AgentResponseParseException(this.message);

  final String message;

  @override
  String toString() => 'AgentResponseParseException: $message';
}

/// Structured explanation of what the model understood and plans to do, shown
/// to the user before any task actions begin.
///
/// [allowedTools] contains model-proposed tool names only; it does not grant
/// execution permission until explicitly confirmed by the user.
class UnderstandingProposal {
  const UnderstandingProposal({
    required this.understanding,
    required this.proposedActions,
    this.allowedTools = const [],
  });

  final String understanding;
  final List<String> proposedActions;

  /// Model-proposed tools for the task (not user-approved on their own).
  final List<String> allowedTools;
}

/// Structured response emitted by the model during the execution loop.
sealed class AgentModelResponse {
  const AgentModelResponse();
}

/// Request from the model to invoke a registered tool.
class ToolCallResponse extends AgentModelResponse {
  const ToolCallResponse({required this.toolName, required this.arguments});

  final String toolName;
  final Map<String, Object?> arguments;
}

/// Final user-facing answer completing the task.
class FinalAnswerResponse extends AgentModelResponse {
  const FinalAnswerResponse({required this.answer});

  final String answer;
}

/// Parses model text output into strict structured contracts.
abstract final class AgentResponseParser {
  static UnderstandingProposal parseUnderstanding(String raw) {
    final map = _decodeJsonObject(raw);
    final understanding = map['understanding'];
    if (understanding is! String || understanding.trim().isEmpty) {
      throw const AgentResponseParseException(
        'Understanding response must contain a non-empty "understanding" string',
      );
    }

    final rawActions = map['proposed_actions'];
    if (rawActions is! List || rawActions.isEmpty) {
      throw const AgentResponseParseException(
        'Understanding response must contain a non-empty "proposed_actions" list',
      );
    }

    final actions = <String>[];
    for (final item in rawActions) {
      if (item is! String || item.trim().isEmpty) {
        throw const AgentResponseParseException(
          'Each item in "proposed_actions" must be a non-empty string',
        );
      }
      actions.add(item.trim());
    }

    final allowedTools = _parseAllowedTools(map['allowed_tools']);

    return UnderstandingProposal(
      understanding: understanding.trim(),
      proposedActions: List.unmodifiable(actions),
      allowedTools: allowedTools,
    );
  }

  static List<String> _parseAllowedTools(Object? rawAllowedTools) {
    if (rawAllowedTools == null) {
      return const [];
    }
    if (rawAllowedTools is! List) {
      throw const AgentResponseParseException(
        '"allowed_tools" must be a list of tool names when provided',
      );
    }
    final seen = <String>{};
    final result = <String>[];
    for (final item in rawAllowedTools) {
      if (item is! String || item.trim().isEmpty) {
        throw const AgentResponseParseException(
          'Each item in "allowed_tools" must be a non-empty string',
        );
      }
      final normalized = item.trim();
      if (seen.add(normalized)) {
        result.add(normalized);
      }
    }
    return List.unmodifiable(result);
  }

  static AgentModelResponse parseStep(String raw) {
    final map = _decodeJsonObject(raw);
    final type = map['type'];
    if (type is! String) {
      throw const AgentResponseParseException(
        'Model response must include a string "type" field',
      );
    }

    switch (type) {
      case 'tool_call':
        final tool = map['tool'];
        if (tool is! String || tool.trim().isEmpty) {
          throw const AgentResponseParseException(
            'tool_call response must include a non-empty "tool" string',
          );
        }
        final args = map['arguments'];
        if (args is! Map) {
          throw const AgentResponseParseException(
            'tool_call response must include an "arguments" JSON object',
          );
        }
        return ToolCallResponse(
          toolName: tool.trim(),
          arguments: Map<String, Object?>.unmodifiable(
            args.map((key, value) => MapEntry(key.toString(), value)),
          ),
        );
      case 'final_answer':
        final answer = map['answer'];
        if (answer is! String || answer.trim().isEmpty) {
          throw const AgentResponseParseException(
            'final_answer response must include a non-empty "answer" string',
          );
        }
        return FinalAnswerResponse(answer: answer.trim());
      default:
        throw AgentResponseParseException(
          'Unsupported model response type: "$type"',
        );
    }
  }

  static Map<String, Object?> _decodeJsonObject(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const AgentResponseParseException(
        'Model returned an empty response',
      );
    }

    final candidate =
        _extractFirstJsonObject(_stripCodeFence(trimmed)) ??
        _extractFirstJsonObject(trimmed);
    if (candidate == null) {
      throw const AgentResponseParseException(
        'Model output does not contain a JSON object',
      );
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(candidate);
    } on FormatException catch (error) {
      throw AgentResponseParseException(
        'Model output is not valid JSON: ${error.message}',
      );
    }
    if (decoded is! Map) {
      throw const AgentResponseParseException(
        'Model output must be a JSON object',
      );
    }
    return decoded.map((key, value) => MapEntry(key.toString(), value));
  }

  static String _stripCodeFence(String input) {
    if (!input.startsWith('```')) return input;
    final firstNewline = input.indexOf('\n');
    if (firstNewline == -1) return input;
    final closingFence = input.lastIndexOf('```');
    if (closingFence <= firstNewline) return input;
    return input.substring(firstNewline + 1, closingFence).trim();
  }

  /// Extracts the first balanced `{...}` object while respecting JSON string
  /// literals and escape sequences so braces inside strings are ignored.
  static String? _extractFirstJsonObject(String input) {
    final start = input.indexOf('{');
    if (start == -1) return null;

    var depth = 0;
    var inString = false;
    var escaped = false;

    for (var i = start; i < input.length; i++) {
      final codeUnit = input.codeUnitAt(i);
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (codeUnit == 0x5C /* \ */ ) {
          escaped = true;
        } else if (codeUnit == 0x22 /* " */ ) {
          inString = false;
        }
        continue;
      }

      if (codeUnit == 0x22 /* " */ ) {
        inString = true;
      } else if (codeUnit == 0x7B /* { */ ) {
        depth++;
      } else if (codeUnit == 0x7D /* } */ ) {
        depth--;
        if (depth == 0) {
          return input.substring(start, i + 1);
        }
      }
    }
    return null;
  }
}
