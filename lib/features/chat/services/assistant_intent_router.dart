import 'dart:convert';

import '../../../core/ai/runtime/inference_coordinator.dart';
import 'assistant_intent.dart';

abstract final class AssistantIntentRouter {
  static Future<AssistantIntent> classify({
    required InferenceCoordinator inference,
    required String message,
    required List<String> conversationContext,
    AssistantIntent? pendingIntent,
    required Set<String> availableCapabilities,
    InferenceOperation? operation,
  }) async {
    final intentOperation =
        operation ??
        InferenceOperation(
          id: 'intent:${DateTime.now().microsecondsSinceEpoch}',
          kind: InferenceOperationKind.chat,
        );
    final prompt = _buildPrompt(
      message: message,
      conversationContext: conversationContext,
      pendingIntent: pendingIntent,
      availableCapabilities: availableCapabilities,
    );

    try {
      final buffer = StringBuffer();
      await for (final token in inference.generate(
        operation: intentOperation,
        prompt: prompt,
      )) {
        buffer.write(token);
      }
      return AssistantIntentParser.parse(
        buffer.toString(),
        availableCapabilities: availableCapabilities,
      );
    } on FormatException {
      return safeFallback();
    } on InferenceCoordinatorBusyException {
      return safeFallback();
    } catch (_) {
      return safeFallback();
    }
  }

  static AssistantIntent safeFallback() {
    return const AssistantIntent(
      category: AssistantIntentCategory.conversation,
      outcome: 'Understand the user before taking action',
      actions: [],
      entities: {},
      parameters: {},
      missing: ['intent'],
      confidence: 0,
      references: [],
      capabilities: [],
      clarificationNeeded: true,
      executionAuthorized: false,
      negativeOrRejected: false,
    );
  }

  static String _buildPrompt({
    required String message,
    required List<String> conversationContext,
    required AssistantIntent? pendingIntent,
    required Set<String> availableCapabilities,
  }) {
    const maxContextLines = 8;
    const maxContextChars = 300;
    final context = conversationContext
        .take(maxContextLines)
        .map(
          (line) => line.length <= maxContextChars
              ? line
              : '${line.substring(0, maxContextChars)}...',
        )
        .join('\n');
    final pending = pendingIntent == null
        ? 'None'
        : jsonEncode({
            'category': pendingIntent.category.name,
            'outcome': pendingIntent.outcome,
            'actions': pendingIntent.actions,
            'entities': pendingIntent.entities,
            'parameters': pendingIntent.parameters,
            'missing': pendingIntent.missing,
            'references': pendingIntent.references,
            'capabilities': pendingIntent.capabilities,
          });

    return '''
You are LatentSpace's intent interpreter. Use the full meaning and conversation context.
Do not route by trigger words. A discussion of an action is not authorization.
Available capabilities: ${availableCapabilities.join(', ')}

Respond ONLY with one JSON object matching:
{
  "category": "conversation|information|action|ambiguous|mixed",
  "outcome": "string",
  "actions": ["string"],
  "entities": {},
  "parameters": {},
  "missing": ["string"],
  "confidence": 0.0,
  "references": ["string"],
  "capabilities": ["string"],
  "clarification_needed": true,
  "execution_authorized": false,
  "negative_or_rejected": false
}

Recent conversation:
$context

Pending intent:
$pending

Latest user message:
$message
''';
  }
}

abstract final class AssistantIntentParser {
  static const _maxTextLength = 500;
  static const _maxListLength = 20;

  static AssistantIntent parse(
    String raw, {
    required Set<String> availableCapabilities,
  }) {
    final decoded = jsonDecode(_extractJsonObject(raw));
    if (decoded is! Map) {
      throw const FormatException('Intent output must be a JSON object');
    }
    final map = decoded.map((key, value) => MapEntry(key.toString(), value));

    final categoryText = _requiredString(map, 'category');
    final category = switch (categoryText) {
      'conversation' => AssistantIntentCategory.conversation,
      'information' => AssistantIntentCategory.information,
      'action' => AssistantIntentCategory.action,
      'ambiguous' => AssistantIntentCategory.ambiguous,
      'mixed' => AssistantIntentCategory.mixed,
      _ => throw const FormatException('Unknown intent category'),
    };

    final outcome = _boundedText(_requiredString(map, 'outcome'));
    final actions = _boundedStringList(map['actions'], fieldName: 'actions');
    final missing = _boundedStringList(map['missing'], fieldName: 'missing');
    final references = _boundedStringList(
      map['references'],
      fieldName: 'references',
    );
    final requestedCapabilities = _boundedStringList(
      map['capabilities'],
      fieldName: 'capabilities',
    );
    final capabilities = requestedCapabilities
        .where(availableCapabilities.contains)
        .toSet()
        .toList(growable: false);

    final confidence = _boundedConfidence(map['confidence']);
    final clarificationNeeded = _requiredBool(map, 'clarification_needed');
    final negativeOrRejected = _requiredBool(map, 'negative_or_rejected');
    final parsedAuthorized = _requiredBool(map, 'execution_authorized');
    final onlyAvailableCapabilities =
        requestedCapabilities.isNotEmpty &&
        requestedCapabilities.every(availableCapabilities.contains);

    return AssistantIntent(
      category: category,
      outcome: outcome,
      actions: actions,
      entities: _boundedMap(map['entities'], fieldName: 'entities'),
      parameters: _boundedMap(map['parameters'], fieldName: 'parameters'),
      missing: missing,
      confidence: confidence,
      references: references,
      capabilities: capabilities,
      clarificationNeeded: clarificationNeeded,
      executionAuthorized:
          !negativeOrRejected &&
          !clarificationNeeded &&
          parsedAuthorized &&
          onlyAvailableCapabilities &&
          confidence >= 0.5,
      negativeOrRejected: negativeOrRejected,
    );
  }

  static String _extractJsonObject(String raw) {
    final trimmed = raw.trim();
    final start = trimmed.indexOf('{');
    final end = trimmed.lastIndexOf('}');
    if (start < 0 || end <= start) {
      throw const FormatException('Intent output has no JSON object');
    }
    return trimmed.substring(start, end + 1);
  }

  static String _requiredString(Map<String, Object?> map, String key) {
    final value = map[key];
    if (value is! String || value.trim().isEmpty) {
      throw FormatException('Missing string field "$key"');
    }
    return value.trim();
  }

  static bool _requiredBool(Map<String, Object?> map, String key) {
    final value = map[key];
    if (value is! bool) {
      throw FormatException('Missing boolean field "$key"');
    }
    return value;
  }

  static double _boundedConfidence(Object? value) {
    if (value is! num) {
      throw const FormatException('Missing numeric field "confidence"');
    }
    final confidence = value.toDouble().clamp(0.0, 1.0);
    return confidence;
  }

  static String _boundedText(String value) {
    if (value.length <= _maxTextLength) return value;
    return value.substring(0, _maxTextLength);
  }

  static List<String> _boundedStringList(
    Object? value, {
    required String fieldName,
  }) {
    if (value is! List) {
      throw FormatException('Missing list field "$fieldName"');
    }
    return value
        .whereType<String>()
        .take(_maxListLength)
        .map(_boundedText)
        .toList(growable: false);
  }

  static Map<String, Object?> _boundedMap(
    Object? value, {
    required String fieldName,
  }) {
    if (value is! Map) {
      throw FormatException('Missing object field "$fieldName"');
    }
    final bounded = <String, Object?>{};
    for (final entry in value.entries.take(_maxListLength)) {
      final key = entry.key.toString();
      final item = entry.value;
      if (item is String) {
        bounded[key] = _boundedText(item);
      } else if (item is num || item is bool || item == null) {
        bounded[key] = item;
      } else if (item is List) {
        bounded[key] = item
            .take(_maxListLength)
            .where((value) => value is String || value is num || value is bool)
            .toList(growable: false);
      }
    }
    return bounded;
  }
}
