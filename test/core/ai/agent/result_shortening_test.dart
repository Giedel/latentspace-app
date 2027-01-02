import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/result_shortening.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_turn.dart';

void main() {
  InferenceModelMessage call(String name, [Map<String, Object?> args = const {}]) =>
      InferenceModelMessage(
        toolCalls: [InferenceToolCall(name: name, arguments: args)],
      );

  InferenceToolResultsMessage result(
    String name,
    Map<String, Object?> response,
  ) => InferenceToolResultsMessage([
    InferenceToolResult(name: name, response: response),
  ]);

  int charsOf(List<InferenceMessage> messages) => messages.fold<int>(
    0,
    (sum, message) => switch (message) {
      InferenceUserMessage(:final text) => sum + text.length,
      InferenceModelMessage(:final text, :final toolCalls) =>
        sum +
            text.length +
            toolCalls.fold(
              0,
              (calls, c) => calls + jsonEncode(c.arguments).length,
            ),
      InferenceToolResultsMessage(:final results) =>
        sum +
            results.fold(
              0,
              (total, r) => total + jsonEncode(r.response).length,
            ),
    },
  );

  test('shortens older lookups to excerpts before touching the newest', () {
    final oldResponse = {
      'status': 'done',
      'id': 'note-1',
      'title': 'Exam notes',
      'content':
          '${'Intro without numbers.\n' * 30}'
          'Exam is on 2027-01-12 at 09:00.\n'
          '${'Outro without numbers.\n' * 30}',
    };
    final newestResponse = {
      'status': 'done',
      'id': 'note-2',
      'title': 'Latest',
      'content': 'Recent content.',
    };
    final messages = <InferenceMessage>[
      const InferenceUserMessage('Check notes'),
      call('read_note', const {'id': 'note-1'}),
      result('read_note', oldResponse),
      call('read_note', const {'id': 'note-2'}),
      result('read_note', newestResponse),
    ];
    final shortened = <Map<String, Object?>>[];
    final limit = charsOf(messages) - 900;

    final ok = ResultShortening(
      messages: messages,
      freeTokens: () => limit - charsOf(messages),
      isChange: (_) => false,
      onShortened: shortened.add,
    ).run();

    expect(ok, isTrue);
    final oldAfter =
        (messages[2] as InferenceToolResultsMessage).results.single.response;
    final newestAfter =
        (messages[4] as InferenceToolResultsMessage).results.single.response;

    expect(oldAfter[ResultShortening.marker], isNotNull);
    expect(oldAfter['id'], 'note-1');
    expect(oldAfter['title'], 'Exam notes');
    expect(oldAfter['content'], contains('2027-01-12'));
    expect(newestAfter, same(newestResponse));
    expect(shortened, [same(oldResponse)]);
  });

  test('keeps failures and change status intact', () {
    final failure = {
      'status': 'failed',
      'error': 'Permission denied',
      'parameters': {'type': 'object', 'properties': {'a': 'b' * 200}},
    };
    final change = {
      'status': 'done',
      'id': 'todo-1',
      'title': 'Buy milk',
      'notes': 'x' * 600,
    };
    final messages = <InferenceMessage>[
      const InferenceUserMessage('Do things'),
      call('create_todo', {'title': 'Buy milk', 'notes': 'x' * 300}),
      result('create_todo', change),
      call('delete_note', const {'id': 'n1'}),
      result('delete_note', failure),
    ];
    final limit = charsOf(messages) - 900;

    final ok = ResultShortening(
      messages: messages,
      freeTokens: () => limit - charsOf(messages),
      isChange: (name) => name == 'create_todo' || name == 'delete_note',
      onShortened: (_) {},
    ).run();

    expect(ok, isTrue);
    final changeAfter =
        (messages[2] as InferenceToolResultsMessage).results.single.response;
    final failureAfter =
        (messages[4] as InferenceToolResultsMessage).results.single.response;

    expect(changeAfter['status'], 'done');
    expect(changeAfter['id'], 'todo-1');
    expect(changeAfter['title'], 'Buy milk');
    expect(changeAfter.containsKey(ResultShortening.marker), isFalse);
    expect(failureAfter['status'], 'failed');
    expect(failureAfter['error'], 'Permission denied');
    expect(failureAfter.containsKey('parameters'), isFalse);
  });

  test('wordsOf keeps digit lines first and copies only original text', () {
    const text = 'Alpha line here.\nBudget is 450 PHP.\nOmega line here.\n';
    final excerpt = ResultShortening.wordsOf(text, 35);
    expect(excerpt, contains('Budget is 450 PHP.'));
    for (final word in excerpt.replaceAll('…', '').split(RegExp(r'\s+'))) {
      if (word.isNotEmpty) expect(text, contains(word));
    }
  });
}
