import 'dart:convert';

import 'package:latentspace/core/ai/agent/agent_conversation.dart';
import 'package:latentspace/core/ai/agent/agent_response.dart';
import 'package:latentspace/core/ai/agent/gateway/action_gateway.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_turn.dart';

/// Lets an engine that only produces text answer turns as well.
///
/// The text of the last message arrives as the prompt.
mixin TextTurns implements StructuredInferenceEngine {
  @override
  Stream<InferenceTurnEvent> generateTurn(InferenceTurnRequest request) =>
      generate((request.messages.last as InferenceUserMessage).text)
          .map(InferenceTextDelta.new);

  @override
  Future<void> prepareTurn(InferenceTurnPreface preface) async {}
}

/// Steps written by a test as JSON, one per generation of its engine:
/// `{"type": "tool_call", "tool": "x", "arguments": {}}` or
/// `{"type": "final_answer", "answer": "x"}`.
///
/// Leaves out what the real conversation and gateway do with a call, so a test
/// can ask the runner for anything, including unknown tools and invalid
/// arguments. Every prompt lists the outcomes of the steps so far.
class ScriptedSteps implements AgentConversation {
  @override
  String get introduction => '';

  @override
  void Function(String text)? onText;

  @override
  void Function(String function, String? activity)? onActivity;

  @override
  int turns = 0;

  @override
  InferenceToolCall? nextCall;

  @override
  late final ActionGateway gateway = _RunsEverything(_outcomes);

  final _outcomes = <String>[];

  @override
  void answer(Map<String, Object?> response) => nextCall = null;

  @override
  bool isShortened(Map<String, Object?> response) => false;

  @override
  void showText(String current) {}

  @override
  InferenceTurnRequest nextTurn({bool isLast = false}) {
    turns++;
    return InferenceTurnRequest(
      systemInstruction: 'Test',
      messages: [
        InferenceUserMessage(
          _outcomes.isEmpty ? 'Start' : _outcomes.join('\n'),
        ),
      ],
    );
  }

  @override
  String? add(InferenceModelMessage reply) {
    final step = jsonDecode(reply.text) as Map<String, Object?>;
    if (step['type'] != 'tool_call') return step['answer']! as String;
    nextCall = InferenceToolCall(
      name: step['tool']! as String,
      arguments: step['arguments']! as Map<String, Object?>,
    );
    return null;
  }

  @override
  String? addLast(InferenceModelMessage reply) {
    final step = jsonDecode(reply.text) as Map<String, Object?>;
    return step['answer'] as String?;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RunsEverything implements ActionGateway {
  _RunsEverything(this._outcomes);

  final List<String> _outcomes;

  @override
  void startTurn() {}

  @override
  Future<GatewayDecision> decide(
    InferenceToolCall call, {
    required bool Function(Map<String, Object?> response) isShortened,
  }) async => ActionRequested(call.name, call.arguments);

  @override
  Map<String, Object?> record(AgentStepObservation outcome) {
    final text = jsonEncode({
      'tool': outcome.toolName,
      'output': outcome.output,
      'is_error': outcome.isError,
    });
    _outcomes.add('Step ${_outcomes.length + 1}: $text');
    return const {};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
