import 'dart:convert';

import 'tools/agent_tool.dart';

/// Formats the available tools for agent prompts.
///
/// The detailed form exposes the full sanitized schemas. Because a full
/// registry can exceed the shared estimated input budget, a compact form keeps
/// every real tool name, concise purpose, and required argument names/types/
/// enums while listing optional argument names. The runtime still validates
/// every call against the complete schema and applies the permission policy.
class AgentToolPromptFormatter {
  const AgentToolPromptFormatter();

  static const _maxCompactDescriptionChars = 56;

  /// Understanding-phase tools in the detailed form.
  String detailedUnderstanding(List<AgentTool> tools) {
    final lines = tools
        .map((tool) => '- ${tool.name} (${tool.risk}): ${tool.description}')
        .join('\n');
    return 'Available tools:\n$lines';
  }

  /// Execution-phase tools as JSON with validator-only metadata removed.
  String detailedExecution(List<AgentTool> tools) {
    final specs = tools
        .map(
          (tool) => {
            'name': tool.name,
            'description': tool.description,
            'risk': tool.risk,
            'parameters': _sanitizeSchema(tool.parameterSchema),
          },
        )
        .toList(growable: false);
    return 'Tools (JSON):\n${jsonEncode(specs)}';
  }

  /// Compact prompt form used when the detailed form does not fit the budget.
  String compact(List<AgentTool> tools) {
    final buffer = StringBuffer(
      'Available tools (compact; req=required(type), opt=optional):',
    );
    if (tools.isEmpty) {
      buffer.write('\n(none)');
      return buffer.toString();
    }
    for (final tool in tools) {
      buffer
        ..writeln()
        ..write('- ${tool.name}: ')
        ..write(_compactDescription(tool.description));
      final arguments = _compactArguments(tool.parameterSchema);
      buffer
        ..write(' | ')
        ..write(arguments.isEmpty ? 'no args' : arguments);
    }
    return buffer.toString();
  }

  /// Names and required arguments only, to leave room for a long tool result.
  ///
  /// The names say what a tool does, and a rejected call explains what is
  /// missing.
  String brief(List<AgentTool> tools) => [
    'Available tools, with required arguments:',
    for (final tool in tools)
      '- ${tool.name}(${_requiredArguments(tool.parameterSchema).join(',')})',
  ].join('\n');

  String _compactDescription(String description) {
    final collapsed = description.replaceAll(RegExp(r'\s+'), ' ').trim();
    final sentenceEnd = collapsed.indexOf('. ');
    final firstSentence = sentenceEnd >= 0
        ? collapsed.substring(0, sentenceEnd + 1)
        : collapsed;
    return _clip(firstSentence, _maxCompactDescriptionChars);
  }

  String _clip(String value, int maxRunes) {
    final runes = value.runes.toList(growable: false);
    if (runes.length <= maxRunes) return value;
    return '${String.fromCharCodes(runes.take(maxRunes - 1))}…';
  }

  String _compactArguments(Map<String, Object?> schema) {
    final rawProperties = schema['properties'];
    final properties = rawProperties is Map
        ? <String, Object?>{
            for (final entry in rawProperties.entries)
              entry.key.toString(): entry.value,
          }
        : const <String, Object?>{};
    final required = _requiredArguments(schema);
    final requiredSet = required.toSet();
    final requiredParts = <String>[
      for (final key in required) '$key:${_typeLabel(properties[key])}',
    ];
    final optional = <String>[
      for (final key in properties.keys)
        if (!requiredSet.contains(key)) key,
    ];
    final parts = <String>[
      if (requiredParts.isNotEmpty) 'req(${requiredParts.join(',')})',
      if (optional.isNotEmpty) 'opt(${optional.join(',')})',
    ];
    return parts.join(' ');
  }

  List<String> _requiredArguments(Map<String, Object?> schema) {
    final required = schema['required'];
    return [
      if (required is List)
        for (final key in required)
          if (key is String) key,
    ];
  }

  String _typeLabel(Object? schema) {
    if (schema is! Map) return 'any';
    final type = schema['type'];
    final label = type is String ? type : 'any';
    final enumValues = schema['enum'];
    if (enumValues is List && enumValues.isNotEmpty) {
      return '$label(${enumValues.join('|')})';
    }
    if (type == 'array' && schema['items'] is Map) {
      return 'array<${_typeLabel(schema['items'])}>';
    }
    if (type == 'object') {
      final properties = schema['properties'];
      if (properties is Map && properties.isNotEmpty) {
        return 'object{${properties.keys.join(',')}}';
      }
    }
    return label;
  }

  /// Strips validator-only metadata before exposing tool schemas in prompts.
  Map<String, Object?> _sanitizeSchema(Map<String, Object?> schema) {
    final copy = Map<String, Object?>.from(schema);
    copy.remove('requiredByOperation');
    return copy;
  }
}
