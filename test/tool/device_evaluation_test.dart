import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/runtime/inference_coordinator.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_turn.dart';

import '../../tool/device_evaluation/evaluation_case.dart';
import '../../tool/device_evaluation/evaluation_cases.dart';
import '../../tool/device_evaluation/evaluation_runner.dart';
import '../../tool/device_evaluation/recording_engine.dart';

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
  late RecordingEngine recording;
  late EvaluationRunner runner;
  late Directory temporary;
  final cases = evaluationCases(DateTime.now());

  setUp(() async {
    model = _Model();
    recording = RecordingEngine(model);
    final inference = InferenceCoordinator(recording);
    await inference.loadModel('model');
    temporary = Directory.systemTemp.createTempSync('evaluation_test_');
    runner = EvaluationRunner(
      inference: inference,
      temporary: temporary,
      recording: recording,
    );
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

  // Run with and without --dart-define=ACT_FIRST=true and SECOND_TURN=true.
  test('each experiment can be told apart in the recording', () async {
    const actsFirst = bool.fromEnvironment('ACT_FIRST');
    const givesSecondTurn = bool.fromEnvironment('SECOND_TURN');
    recording.takeTurns();
    final result = await run('add/two_things', [
      call('inspectDomain', {'domain': 'todos', 'action': 'add'}),
      call('create_todo', {'title': 'Buy balloons'}),
      call('inspectDomain', {'domain': 'notes', 'action': 'add'}),
      const InferenceTextDelta('I have added both.'),
      call('create_note', {'title': 'Party', 'content': 'cake and music'}),
      const InferenceTextDelta('Both are saved.'),
    ]);
    final turns = recording.takeTurns();
    expect(turns.first, isNot(contains('(act first)')));
    expect(
      turns.skip(1),
      everyElement(
        actsFirst ? contains('(act first)') : isNot(contains('(act first)')),
      ),
    );
    expect(
      turns.where((turn) => turn.contains('(second turn)')),
      hasLength(givesSecondTurn ? 1 : 0),
    );

    expect(result.isCorrect, givesSecondTurn);
    final before = result.beforeSecondTurn;
    expect(result.toJson().containsKey('before_second_turn'), givesSecondTurn);
    if (!givesSecondTurn) return;
    // Without the extra turn only the to-do would have been added.
    expect(before!.isCorrect, isFalse);
    expect(before.changes.single.table, 'todo_items');
    expect(before.calls.single.name, 'create_todo');
    expect(before.answer, contains('I have added both.'));
    expect(before.total, lessThanOrEqualTo(result.total));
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
