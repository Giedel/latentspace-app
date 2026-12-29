import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/runtime/inference_coordinator.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_engine.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/tool_reversibility.dart';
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
  "negative_or_rejected":false,
  "response":null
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
      expect(intent.response, isNull);
    });

    test('parses a conversational response alongside classification', () {
      final intent = AssistantIntentParser.parse(
        validIntentJson.replaceFirst('"response":null', '"response":"Hello."'),
        availableCapabilities: availableCapabilities,
      );
      expect(intent.response, 'Hello.');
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

    test('rejectsProseMultipleObjectsAndMalformedJson', () {
      final invalidOutputs = [
        'Here is the result: $validIntentJson',
        '$validIntentJson I hope this helps.',
        '$validIntentJson\n$validIntentJson',
        '{"category":"action",}',
      ];

      for (final output in invalidOutputs) {
        expect(
          () => AssistantIntentParser.parse(
            output,
            availableCapabilities: availableCapabilities,
          ),
          throwsFormatException,
          reason: 'output must be exactly one JSON object: $output',
        );
      }
    });

    test('accepts one code block around the object, and nothing else', () {
      for (final fenced in [
        '```json\n$validIntentJson\n```',
        '```\n$validIntentJson\n```\n',
      ]) {
        final intent = AssistantIntentParser.parse(
          fenced,
          availableCapabilities: availableCapabilities,
        );
        expect(intent.executionAuthorized, isTrue);
      }
      for (final invalid in [
        'Sure:\n```json\n$validIntentJson\n```',
        '```json\n$validIntentJson\n```\nDone!',
        '```json\n$validIntentJson\n```\n```json\n$validIntentJson\n```',
      ]) {
        expect(
          () => AssistantIntentParser.parse(
            invalid,
            availableCapabilities: availableCapabilities,
          ),
          throwsFormatException,
          reason: invalid,
        );
      }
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

    test('acceptsConfidenceBoundariesWithoutAuthorizingLowConfidence', () {
      final zero = parseIntent(confidence: 0);
      final typical = parseIntent(confidence: 0.85);
      final one = parseIntent(confidence: 1);

      expect(zero.confidence, 0);
      expect(zero.executionAuthorized, isFalse);
      expect(typical.executionAuthorized, isTrue);
      expect(one.executionAuthorized, isTrue);
    });

    test('rejectsInvalidConfidenceValues', () {
      for (final confidence in [-0.5, 1.5, 'high']) {
        expect(
          () => parseIntent(confidence: confidence),
          throwsFormatException,
          reason: 'confidence $confidence must not be clamped or coerced',
        );
      }

      expect(
        () => AssistantIntentParser.parse(
          validIntentJson.replaceFirst(
            '"confidence":0.85',
            '"confidence":1e999',
          ),
          availableCapabilities: availableCapabilities,
        ),
        throwsFormatException,
        reason: 'non-finite decoded confidence is invalid',
      );
    });

    test('rejectsMalformedRequiredFieldsAndUnknownCategories', () {
      final missingField = intentData()..remove('outcome');
      final wrongFieldType = intentData()..['execution_authorized'] = 'true';
      final unknownCategory = intentData()..['category'] = 'schedule';
      final unsupportedField = intentData()..['extra'] = 'unexpected';

      for (final data in [
        missingField,
        wrongFieldType,
        unknownCategory,
        unsupportedField,
      ]) {
        expect(() => parseIntentData(data), throwsFormatException);
      }
    });

    test('rejectsOversizedOrWronglyTypedFields', () {
      final oversizedOutcome = intentData()..['outcome'] = 'x' * 501;
      final wrongActionItem = intentData()..['actions'] = ['valid', 2];
      final oversizedActions = intentData()
        ..['actions'] = List<String>.filled(21, 'action');
      final oversizedEntities = intentData()
        ..['entities'] = {for (var i = 0; i < 21; i++) 'key$i': i};
      final oversizedKey = intentData()..['entities'] = {'k' * 101: 'value'};
      final nestedMap = intentData()
        ..['parameters'] = {
          'nested': {'value': 'unsupported'},
        };
      final oversizedLeafList = intentData()
        ..['parameters'] = {'values': List<int>.generate(21, (index) => index)};
      final nestedLeafList = intentData()
        ..['parameters'] = {
          'values': [
            ['nested'],
          ],
        };

      for (final data in [
        oversizedOutcome,
        wrongActionItem,
        oversizedActions,
        oversizedEntities,
        oversizedKey,
        nestedMap,
        oversizedLeafList,
        nestedLeafList,
      ]) {
        expect(() => parseIntentData(data), throwsFormatException);
      }
    });

    test('doesNotAuthorizeConversationOrContradictoryIntent', () {
      final conversation = intentData()
        ..['category'] = 'conversation'
        ..['actions'] = <String>[]
        ..['capabilities'] = <String>[];
      final noActions = intentData()..['actions'] = <String>[];
      final noCapabilities = intentData()..['capabilities'] = <String>[];
      final clarification = intentData()..['clarification_needed'] = true;
      final rejected = intentData()..['negative_or_rejected'] = true;

      for (final data in [
        conversation,
        noActions,
        noCapabilities,
        clarification,
        rejected,
      ]) {
        expect(parseIntentData(data).executionAuthorized, isFalse);
      }
    });

    test('failsClosedForUnknownAndMixedUnavailableCapabilities', () {
      final unknown = intentData()..['capabilities'] = ['missing'];
      final mixed = intentData()
        ..['capabilities'] = ['create_reminder', 'missing'];

      expect(parseIntentData(unknown).executionAuthorized, isFalse);
      expect(parseIntentData(mixed).executionAuthorized, isFalse);
    });

    test('preservesIndirectReminderIntent', () async {
      const message = "Could you make sure I don't miss my flight?";
      final result = await classifyFixture(
        message: "Could you make sure I don't miss my flight?",
        response: intentData(actions: const ['Create reminder']),
      );

      expect(result.prompt, contains(message));
      expect(result.intent.category, AssistantIntentCategory.action);
      expect(result.intent.actions, ['Create reminder']);
      expect(result.intent.executionAuthorized, isTrue);
    });

    test('keepsActionRelatedConversationNonExecutable', () async {
      final messages = [
        'I have a flight tomorrow.',
        'I wish I had more time to exercise.',
        'I already paid my electricity bill.',
        'Should I delete old notes?',
      ];

      for (final message in messages) {
        final result = await classifyFixture(
          message: message,
          response: intentData(
            category: 'conversation',
            actions: const [],
            capabilities: const [],
            executionAuthorized: false,
          ),
        );
        expect(result.prompt, contains(message));
        expect(result.intent.category, AssistantIntentCategory.conversation);
        expect(result.intent.executionAuthorized, isFalse);
      }
    });

    test('recognizesInformationQuestionsWithoutAction', () async {
      const message = 'What time is my flight?';
      final result = await classifyFixture(
        message: 'What time is my flight?',
        response: intentData(
          category: 'information',
          actions: const [],
          capabilities: const [],
          executionAuthorized: false,
        ),
      );

      expect(result.prompt, contains(message));
      expect(result.intent.category, AssistantIntentCategory.information);
      expect(result.intent.actions, isEmpty);
      expect(result.intent.executionAuthorized, isFalse);
    });

    test('representsMultipleObjectivesAsMixed', () async {
      const message = 'What time is my flight? Remind me to pack at 6.';
      final result = await classifyFixture(
        message: 'What time is my flight? Remind me to pack at 6.',
        response: intentData(
          category: 'mixed',
          actions: const ['Find flight time', 'Create packing reminder'],
          capabilities: const ['research', 'create_reminder'],
        ),
      );

      expect(result.prompt, contains(message));
      expect(result.intent.category, AssistantIntentCategory.mixed);
      expect(result.intent.actions, hasLength(2));
      expect(result.intent.executionAuthorized, isTrue);
    });

    test('handlesWorkoutTrackingAndSchedulingRequests', () async {
      final tracking = await classifyFixture(
        message: 'Help me keep track of my workouts.',
        response: intentData(
          category: 'ambiguous',
          actions: const ['Set up workout tracking'],
          capabilities: const ['create_note'],
          executionAuthorized: false,
        ),
      );
      final scheduled = await classifyFixture(
        message: 'Put my workout at 6 tomorrow.',
        response: intentData(
          actions: const ['Create a workout reminder'],
          capabilities: const ['create_reminder'],
        ),
      );

      expect(tracking.intent.category, AssistantIntentCategory.ambiguous);
      expect(tracking.intent.executionAuthorized, isFalse);
      expect(scheduled.intent.category, AssistantIntentCategory.action);
      expect(scheduled.intent.actions, ['Create a workout reminder']);
      expect(scheduled.intent.executionAuthorized, isTrue);
    });

    test('cancelsAndFallsBackWhenUtf8OutputExceedsLimit', () async {
      final engine = _ScriptedInferenceEngine(['x' * 8191, 'é']);

      final intent = await _classifyWithEngine(engine);

      expect(intent.executionAuthorized, isFalse);
      expect(engine.cancelCount, 1);
      expect(engine.consumedTokenCount, 2);
    });

    test('stopsConsumingTokensAfterOutputLimit', () async {
      final engine = _ScriptedInferenceEngine([
        'x' * 4096,
        'x' * 4096,
        'x',
        'must not be consumed',
      ]);

      await _classifyWithEngine(engine);

      expect(engine.cancelCount, 1);
      expect(engine.consumedTokenCount, 3);
    });

    test('doesNotParseValidPartialOutputAfterCancellation', () async {
      final engine = _BlockingInferenceEngine(validIntentJson);
      final inference = InferenceCoordinator(engine);
      unawaited(inference.loadModel('test-model'));
      final operation = InferenceOperation(
        id: 'intent:cancellation-test',
        kind: InferenceOperationKind.chat,
      );
      final classification =
          AssistantIntentRouter.classify(
            inference: inference,
            message: 'Set a reminder.',
            conversationContext: const [],
            availableTools: _availableTools,
            operation: operation,
          ).then<Object?>(
            (intent) => intent,
            onError: (Object error, StackTrace stackTrace) => error,
          );

      await engine.outputEmitted.future;
      await inference.cancel(operation);

      final cancellation = await classification;
      expect(cancellation, isA<InferenceCancelledException>());
    });

    test('skipsPreflightForOversizedLatestUserMessage', () async {
      final engine = _ScriptedInferenceEngine([validIntentJson]);

      final intent = await AssistantIntentRouter.classify(
        inference: _readyTestCoordinator(engine),
        message: 'é' * 4097,
        conversationContext: const [],
        availableTools: _availableTools,
      );

      expect(engine.generateCallCount, 0);
      expect(intent.executionAuthorized, isFalse);
    });
  });
}

const availableCapabilities = {'create_note', 'create_reminder', 'research'};

InferenceCoordinator _readyTestCoordinator(InferenceEngine engine) {
  final coordinator = InferenceCoordinator(engine);
  unawaited(coordinator.loadModel('test-model'));
  return coordinator;
}

Map<String, Object?> intentData({
  String category = 'action',
  Object? confidence = 0.85,
  List<String> actions = const ['Create reminder'],
  List<String> capabilities = const ['create_reminder'],
  bool executionAuthorized = true,
}) {
  return {
    'category': category,
    'outcome': 'Create a reminder',
    'actions': actions,
    'entities': <String, Object?>{'item': 'flight'},
    'parameters': <String, Object?>{'time': 'tomorrow'},
    'missing': <String>[],
    'confidence': confidence,
    'references': <String>[],
    'capabilities': capabilities,
    'clarification_needed': false,
    'execution_authorized': executionAuthorized,
    'negative_or_rejected': false,
  };
}

const validIntentJson =
    '{"category":"action","outcome":"Create a reminder",'
    '"actions":["Create reminder"],"entities":{"item":"flight"},'
    '"parameters":{"time":"tomorrow"},"missing":[],"confidence":0.85,'
    '"references":[],"capabilities":["create_reminder"],'
    '"clarification_needed":false,"execution_authorized":true,'
    '"negative_or_rejected":false,'
    '"response":null}';

AssistantIntent parseIntent({
  String category = 'action',
  Object? confidence = 0.85,
  List<String> actions = const ['Create reminder'],
  List<String> capabilities = const ['create_reminder'],
  bool executionAuthorized = true,
}) {
  return parseIntentData(
    intentData(
      category: category,
      confidence: confidence,
      actions: actions,
      capabilities: capabilities,
      executionAuthorized: executionAuthorized,
    ),
  );
}

AssistantIntent parseIntentData(Map<String, Object?> data) {
  return AssistantIntentParser.parse(
    jsonEncode(data),
    availableCapabilities: availableCapabilities,
  );
}

final List<AgentTool> _availableTools = availableCapabilities
    .map(_IntentTestTool.new)
    .toList(growable: false);

Future<({AssistantIntent intent, String prompt})> classifyFixture({
  required String message,
  required Map<String, Object?> response,
}) async {
  final engine = _ScriptedInferenceEngine([jsonEncode(response)]);
  final intent = await _classifyWithEngine(engine, message: message);
  return (intent: intent, prompt: engine.lastPrompt!);
}

Future<AssistantIntent> _classifyWithEngine(
  _ScriptedInferenceEngine engine, {
  String message = 'Set a reminder.',
}) {
  final inference = InferenceCoordinator(engine);
  unawaited(inference.loadModel('test-model'));
  return AssistantIntentRouter.classify(
    inference: inference,
    message: message,
    conversationContext: const [],
    availableTools: _availableTools,
  );
}

class _IntentTestTool implements AgentTool {
  const _IntentTestTool(this.name);

  @override
  final String name;

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  String get description => 'Supports the $name task.';

  @override
  String get risk => ToolRisk.safe;

  @override
  ToolReversibility get reversibility => ToolReversibility.noSideEffects;

  @override
  Map<String, Object?> get parameterSchema => const {
    'type': 'object',
    'properties': <String, Object?>{},
    'required': <String>[],
  };

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async => const ToolResult({});
}

class _ScriptedInferenceEngine implements InferenceEngine {
  _ScriptedInferenceEngine(this.tokens);

  final List<String> tokens;
  int cancelCount = 0;
  int consumedTokenCount = 0;
  int generateCallCount = 0;
  String? lastPrompt;

  @override
  Future<void> dispose() async {}

  @override
  Stream<String> generate(String prompt) async* {
    generateCallCount++;
    lastPrompt = prompt;
    for (final token in tokens) {
      consumedTokenCount++;
      yield token;
    }
  }

  @override
  Future<void> cancel() async {
    cancelCount++;
  }

  @override
  Future<void> loadModel(String modelPath) async {}
}

class _BlockingInferenceEngine implements InferenceEngine {
  _BlockingInferenceEngine(this.output);

  final String output;
  final Completer<void> outputEmitted = Completer<void>();
  final Completer<void> _cancelled = Completer<void>();

  @override
  Future<void> dispose() async {}

  @override
  Stream<String> generate(String prompt) async* {
    yield output;
    outputEmitted.complete();
    await _cancelled.future;
  }

  @override
  Future<void> cancel() async {
    if (!_cancelled.isCompleted) _cancelled.complete();
  }

  @override
  Future<void> loadModel(String modelPath) async {}
}
