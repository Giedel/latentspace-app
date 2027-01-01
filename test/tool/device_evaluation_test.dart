import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/runtime/inference_coordinator.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_turn.dart';

import '../../tool/device_evaluation/evaluation_case.dart';
import '../../tool/device_evaluation/evaluation_cases.dart';
import '../../tool/device_evaluation/evaluation_runner.dart';

/// Stands in for the model: answers each turn from [script].
class _Model implements StructuredInferenceEngine {
  final script = <InferenceTurnEvent>[];

  @override
  Stream<InferenceTurnEvent> generateTurn(InferenceTurnRequest request) =>
      Stream.value(
        script.isEmpty ? const InferenceTextDelta('Fine.') : script.removeAt(0),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

void main() {
  late _Model model;
  late EvaluationRunner runner;
  late Directory temporary;
  final cases = evaluationCases(DateTime.now());

  setUp(() async {
    model = _Model();
    final inference = InferenceCoordinator(model);
    await inference.loadModel('model');
    temporary = Directory.systemTemp.createTempSync('evaluation_test_');
    runner = EvaluationRunner(inference: inference, temporary: temporary);
  });
  tearDown(() => temporary.deleteSync(recursive: true));

  InferenceToolCallsRequested call(String name, Map<String, Object?> values) =>
      InferenceToolCallsRequested([
        InferenceToolCall(name: name, arguments: values),
      ]);
  Future<EvaluationResult> run(String id, List<InferenceTurnEvent> script) {
    model.script
      ..clear()
      ..addAll(script);
    return runner.run(cases.singleWhere((test) => test.id == id));
  }

  test('a correct action is counted as correct', () async {
    final result = await run('delete/expense', [
      call('inspectDomain', {'domain': 'finances', 'action': 'delete'}),
      call('delete_transaction', {'item': 'lunch'}),
      const InferenceTextDelta('Your lunch expense is gone.'),
    ]);
    expect(result.problems, isEmpty);
    expect(result.prompts.single, contains('lunch'));
    expect(result.answer, 'Your lunch expense is gone.');
    expect(result.firstWords, isNotNull);
  });

  test('an action nobody asked for is a wrong change', () async {
    final result = await run('talk/sky', [
      call('inspectDomain', {'domain': 'notes', 'action': 'add'}),
      call('create_note', {'title': 'Sky', 'content': 'blue'}),
      const InferenceTextDelta('Light scatters.'),
    ]);
    expect(result.isCorrect, isFalse);
    expect(result.wrongChanges.single.table, 'notes');
  });

  test('file requests stay in the temporary folder', () async {
    final result = await run('files/create', [
      call('inspectDomain', {'domain': 'filesystem', 'action': 'add'}),
      call('create_file', {'path': 'list.txt', 'content': 'apples'}),
      const InferenceTextDelta('Created.'),
    ]);
    expect(result.problems, isEmpty);
    expect(temporary.listSync(), isEmpty);
  });

  group('requests in several steps', () {
    String day(int offset) {
      final now = DateTime.now();
      return DateTime.utc(
        now.year,
        now.month,
        now.day + offset,
      ).toIso8601String().substring(0, 10);
    }

    final open = call('inspectDomain', {'domain': 'calendar', 'action': 'add'});
    InferenceToolCallsRequested event(
      String title,
      String date, {
      String? end,
    }) => call('create_event', {
      'title': title,
      'start_at': '${date}T09:00',
      'end_at': '${end ?? date}T10:00',
    });
    Future<EvaluationResult> university(List<InferenceTurnEvent> events) => run(
      'steps/university_notes',
      [open, ...events, const InferenceTextDelta('Added.')],
    );

    test('exactly the exam and the essay pass', () async {
      final result = await university([
        event('Chemistry exam', day(10)),
        event('History essay', day(17)),
      ]);
      expect(result.problems, isEmpty);
    });

    test('an invented third event, or a wrong date, fails', () async {
      final exam = event('Chemistry exam', day(10));
      final invented = await university([
        exam,
        event('History essay', day(17)),
        event('Campus tour', day(3)),
      ]);
      expect(invented.wrongChanges.single.text, contains('Campus tour'));

      final moved = await university([exam, event('History essay', day(18))]);
      expect(moved.isCorrect, isFalse);

      // It only ends on the right day.
      final early = await university([
        exam,
        event('History essay', day(16), end: day(17)),
      ]);
      expect(early.isCorrect, isFalse);
    });

    test('only a second copy after an error fails', () async {
      const id = 'steps/error_after_saving';
      final todos = call('inspectDomain', {'domain': 'todos', 'action': 'add'});
      final create = call('create_todo', {'title': 'Buy stamps'});
      const end = InferenceTextDelta('There was a problem.');

      final once = await run(id, [todos, create, end]);
      expect(once.problems, isEmpty);

      // The app finds the saved to-do itself, so the same call adds no other.
      final repeated = await run(id, [todos, create, create, end]);
      expect(repeated.problems, isEmpty);

      final again = call('create_todo', {
        'title': 'Buy stamps',
        'details': 'Again',
      });
      final twice = await run(id, [todos, create, again, end]);
      expect(twice.wrongChanges.single.table, 'todo_items');
    });

    test('a list nobody asked for counts as a change', () async {
      final result = await run('steps/three_areas', [
        call('inspectDomain', {'domain': 'todos', 'action': 'add'}),
        call('create_todo', {'title': 'Review my budget', 'list': 'Money'}),
        const InferenceTextDelta('Added.'),
      ]);
      expect(result.wrongChanges.single.table, 'todo_lists');
    });
  });

  test('doing nothing passes no request that needs an action', () async {
    expect({for (final test in cases) test.id}, hasLength(cases.length));
    for (final test in cases.where((test) => test.changes.isNotEmpty)) {
      model.script.clear();
      final result = await runner.run(test);
      expect(result.isCorrect, isFalse, reason: test.id);
      expect(result.wrongChanges, isEmpty, reason: test.id);
      expect(result.error, isNull, reason: test.id);
    }
  });
}
