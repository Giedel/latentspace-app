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

  test('leaves a turn that already fits unchanged', () {
    final request = turn([
      const InferenceUserMessage('Old'),
      const InferenceModelMessage(text: 'Reply'),
      const InferenceUserMessage('New'),
    ]);
    expect(budget(100000).fitTurn(request)!.messages, request.messages);
  });

  test('drops whole old exchanges before touching current results', () {
    final current = [
      const InferenceUserMessage('New request'),
      call('list_notes'),
      result('list_notes'),
    ];
    final request = turn([
      InferenceUserMessage('Old request ${'x' * 300}'),
      call('read_note'),
      result('read_note'),
      const InferenceModelMessage(text: 'Old answer'),
      ...current,
    ]);
    final limit = budget(100000).estimateTurn(turn(current));
    expect(budget(limit).fitTurn(request)!.messages, current);
  });

  test('then shortens older results but keeps whether they worked', () {
    final request = turn([
      const InferenceUserMessage('Request'),
      call('create_todo'),
      result('create_todo', status: 'failed'),
      call('list_notes'),
      result('list_notes'),
    ]);
    final limit = budget(100000).estimateTurn(request) - 40;
    final fitted = budget(limit).fitTurn(request)!.messages;

    final older = (fitted[2] as InferenceToolResultsMessage).results.single;
    expect(older.name, 'create_todo');
    expect(older.response['status'], 'failed');
    expect(older.response, isNot(contains('body')));
    expect(fitted.first, same(request.messages.first));
    expect(fitted.last, same(request.messages.last));
  });

  test('returns null when the request itself cannot fit', () {
    final request = turn([InferenceUserMessage('word ' * 200)]);
    expect(budget(50).fitTurn(request), isNull);
  });
}
