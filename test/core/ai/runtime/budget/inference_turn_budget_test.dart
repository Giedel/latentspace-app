import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/runtime/budget/inference_budget_policy.dart';
import 'package:latentspace/core/ai/runtime/budget/inference_input_budget.dart';
import 'package:latentspace/core/ai/runtime/budget/inference_turn_budget.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_turn.dart';

void main() {
  InferenceInputBudget budget(int tokens) => InferenceInputBudget(
    policy: InferenceBudgetPolicy(
      inputLimitTokens: tokens,
      safetyMarginTokens: 0,
    ),
  );
  InferenceTurnRequest turn(
    List<InferenceMessage> messages, {
    List<InferenceToolDeclaration> tools = const [],
  }) => InferenceTurnRequest(
    systemInstruction: 'Rules',
    messages: messages,
    tools: tools,
  );
  InferenceModelMessage call(String name) => InferenceModelMessage(
    toolCalls: [InferenceToolCall(name: name, arguments: const {})],
  );
  InferenceToolResultsMessage result(String name, {String status = 'ok'}) =>
      InferenceToolResultsMessage([
        InferenceToolResult(
          name: name,
          response: {'status': status, 'body': 'data ' * 60},
        ),
      ]);

  test('counts declarations, calls, and results', () {
    final large = budget(100000);
    final plain = turn(const [InferenceUserMessage('Hi')]);
    final withTool = turn(
      const [InferenceUserMessage('Hi')],
      tools: const [
        InferenceToolDeclaration(
          name: 'list_notes',
          description: 'List notes.',
          parameters: {'type': 'object'},
        ),
      ],
    );
    final withResult = turn([
      const InferenceUserMessage('Hi'),
      call('list_notes'),
      result('list_notes'),
    ]);
    expect(
      large.estimateTurn(withTool),
      greaterThan(large.estimateTurn(plain)),
    );
    expect(
      large.estimateTurn(withResult),
      greaterThan(large.estimateTurn(plain) + 90),
    );
  });

  test('failure diagnostics never contain content', () {
    final failure = budget(10)
        .validateTurn(turn(const [InferenceUserMessage('my secret text')]))!;
    expect(failure.message, isNot(contains('secret')));
    expect(failure.diagnostics.toString(), isNot(contains('secret')));
  });

  test('default policy reserves room for the answer in a shared limit', () {
    final policy = InferenceBudgetPolicy();
    expect(policy.limitMode, InferenceLimitMode.sharedTotalLimit);
    expect(policy.inputLimitTokens, 4096);
    expect(policy.outputReserveTokens, 256);
    expect(policy.safetyMarginTokens, 256);
    expect(policy.effectiveInputBudgetTokens, 3584);
  });

  test('uses heldTokens when plausible, clamped against half the estimate', () {
    final request = turn([
      const InferenceUserMessage('Old request'),
      call('list_notes'),
      result('list_notes'),
      const InferenceUserMessage('Follow up'),
    ]);
    final large = budget(100000);
    final prefaceEstimate = large.estimatePreface(request.preface);
    final fullEstimate = large.estimateTurn(request);

    expect(
      large.estimateTurn(request, heldTokens: prefaceEstimate + 20),
      fullEstimate + 20,
    );
    expect(
      large.estimateTurn(request, heldTokens: 1),
      fullEstimate - prefaceEstimate + prefaceEstimate ~/ 2,
    );
  });
}
