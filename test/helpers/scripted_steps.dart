import 'dart:convert';

import 'package:latentspace/core/ai/agent/agent_response.dart';
import 'package:latentspace/core/ai/agent/gateway/action_session.dart';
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
/// Leaves out what the real session does with a call, so a test can ask the
/// runner for anything, including unknown tools and invalid arguments. Every
/// prompt lists the outcomes of the steps so far.
class ScriptedSteps implements ActionSession {
  @override
  String introduction = '';

  @override
  void Function(String text)? onText;

  @override
  List<InferenceMessage>? get continuation => null;

  final _outcomes = <String>[];

  @override
  Future<AgentModelResponse> next(
    TurnRunner runTurn, {
    AgentStepObservation? previous,
  }) async {
    if (previous != null) {
      final outcome = jsonEncode({
        'tool': previous.toolName,
        'output': previous.output,
        'is_error': previous.isError,
      });
      _outcomes.add('Step ${_outcomes.length + 1}: $outcome');
    }
    final text = StringBuffer();
    await runTurn(
      InferenceTurnRequest(
        systemInstruction: 'Test',
        messages: [
          InferenceUserMessage(
            _outcomes.isEmpty ? 'Start' : _outcomes.join('\n'),
          ),
        ],
      ),
      (event) {
        if (event is InferenceTextDelta) text.write(event.text);
      },
    );
    final step = jsonDecode(text.toString()) as Map<String, Object?>;
    return step['type'] == 'tool_call'
        ? ToolCallResponse(
            toolName: step['tool']! as String,
            arguments: step['arguments']! as Map<String, Object?>,
          )
        : FinalAnswerResponse(answer: step['answer']! as String);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
