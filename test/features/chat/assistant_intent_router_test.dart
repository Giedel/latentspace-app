import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/features/chat/services/assistant_intent.dart';
import 'package:latentspace/features/chat/services/assistant_intent_router.dart';

void main() {
  group('AssistantIntentParser', () {
    test('parses structured mixed intent and bounds capability names', () {
      const raw = '''
{
  "category":"mixed",
  "outcome":"Check the weather and add packing to my reminders",
  "actions":["Check weather","Create reminder"],
  "entities":{"location":"tomorrow","item":"packing"},
  "parameters":{"time":"tomorrow"},
  "missing":[],"confidence":0.91,
  "references":["travel tomorrow"],
  "capabilities":["research","create_reminder"],
  "clarification_needed":false,
  "execution_authorized":true,
  "negative_or_rejected":false
}
''';

      final intent = AssistantIntentParser.parse(
        raw,
        availableCapabilities: const {'research', 'create_reminder'},
      );

      expect(intent.category, AssistantIntentCategory.mixed);
      expect(intent.actions, ['Check weather', 'Create reminder']);
      expect(intent.capabilities, ['research', 'create_reminder']);
      expect(intent.executionAuthorized, isTrue);
    });

    test('rejects malformed and unknown category output', () {
      expect(
        () => AssistantIntentParser.parse(
          '{"category":"unknown"}',
          availableCapabilities: const {},
        ),
        throwsFormatException,
      );

      expect(
        () => AssistantIntentParser.parse(
          'not json',
          availableCapabilities: const {},
        ),
        throwsFormatException,
      );
    });

    test('safe fallback never authorizes execution', () {
      final intent = AssistantIntentRouter.safeFallback();

      expect(intent.category, AssistantIntentCategory.conversation);
      expect(intent.clarificationNeeded, isTrue);
      expect(intent.executionAuthorized, isFalse);
      expect(intent.negativeOrRejected, isFalse);
    });

    test('negative intent cannot authorize execution', () {
      const raw = '''
{
  "category":"action",
  "outcome":"Cancel the reminder",
  "actions":["Cancel reminder"],
  "entities":{},"parameters":{},
  "missing":[],"confidence":0.99,
  "references":[],"capabilities":["delete_reminder"],
  "clarification_needed":false,
  "execution_authorized":true,
  "negative_or_rejected":true
}
''';

      final intent = AssistantIntentParser.parse(
        raw,
        availableCapabilities: const {'delete_reminder'},
      );

      expect(intent.negativeOrRejected, isTrue);
      expect(intent.executionAuthorized, isFalse);
    });

    test('clarification-required intent cannot authorize execution', () {
      const raw = '''
{
  "category":"ambiguous",
  "outcome":"Clarify the reminder",
  "actions":["Create reminder"],
  "entities":{},"parameters":{},
  "missing":["time"],"confidence":0.99,
  "references":[],"capabilities":["create_reminder"],
  "clarification_needed":true,
  "execution_authorized":true,
  "negative_or_rejected":false
}
''';

      final intent = AssistantIntentParser.parse(
        raw,
        availableCapabilities: const {'create_reminder'},
      );

      expect(intent.clarificationNeeded, isTrue);
      expect(intent.executionAuthorized, isFalse);
    });

    test('unknown capabilities cannot authorize execution', () {
      const raw = '''
{
  "category":"action",
  "outcome":"Invent an action",
  "actions":["Invent action"],
  "entities":{},"parameters":{},
  "missing":[],"confidence":0.99,
  "references":[],"capabilities":["invented"],
  "clarification_needed":false,
  "execution_authorized":true,
  "negative_or_rejected":false
}
''';

      final intent = AssistantIntentParser.parse(
        raw,
        availableCapabilities: const {'create_note'},
      );

      expect(intent.capabilities, isEmpty);
      expect(intent.executionAuthorized, isFalse);
    });

    test('bounds confidence and collected text lists', () {
      final longText = 'x' * 5000;
      final raw =
          '{"category":"action","outcome":"$longText","actions":["$longText"],'
          '"entities":{},"parameters":{},"missing":[],"confidence":4.5,'
          '"references":[],"capabilities":[],"clarification_needed":false,'
          '"execution_authorized":false,"negative_or_rejected":false}';

      final intent = AssistantIntentParser.parse(
        raw,
        availableCapabilities: const {},
      );

      expect(intent.confidence, 1);
      expect(intent.outcome.length, lessThanOrEqualTo(500));
      expect(intent.actions.single.length, lessThanOrEqualTo(500));
    });
  });
}
