// Measures the assistant with the real model on a phone. See README.md.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latentspace/core/ai/runtime/engines/litert/litert_engine.dart';
import 'package:latentspace/core/ai/runtime/model_lifecycle/model_lifecycle_state.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'evaluation_case.dart';
import 'evaluation_cases.dart';
import 'evaluation_runner.dart';
import 'recording_engine.dart';

/// Names the results file, so a second run does not continue the first.
const _run = String.fromEnvironment('EVAL_RUN', defaultValue: '1');

/// Runs only cases whose id contains this.
const _only = String.fromEnvironment('EVAL_ONLY');

/// Experiments this build has switched on. Kept with every result.
const _flags = [
  if (bool.fromEnvironment('ACT_FIRST')) 'ACT_FIRST',
  if (bool.fromEnvironment('SECOND_TURN')) 'SECOND_TURN',
];

final _status = ValueNotifier('Loading the model…');

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    Directionality(
      textDirection: TextDirection.ltr,
      child: ColoredBox(
        color: const Color(0xFF101014),
        child: Center(
          child: ValueListenableBuilder(
            valueListenable: _status,
            builder: (_, text, _) => Text(
              '$text\n\nTesting LatentSpace.\nYour own data is not used.\n'
              'Please leave this open.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFFE6E6F0), fontSize: 18),
            ),
          ),
        ),
      ),
    ),
  );
  _evaluate().catchError((Object error, StackTrace stackTrace) {
    _status.value = 'Stopped: $error';
    debugPrint('EVALUATION FAILED $error\n$stackTrace');
  });
}

/// Overrides the phone's screen timeout, which is shorter than a full run.
Future<void> _keepScreenOn(bool isOn) =>
    const MethodChannel('com.latentspace.app/keep_screen_on')
        .invokeMethod<void>('set', isOn);

Future<void> _evaluate() async {
  await _keepScreenOn(true);
  // Only loads the model. The app's own database is never opened.
  final engine = RecordingEngine(LiteRtEngine());
  final app = ProviderContainer(
    overrides: [inferenceEngineProvider.overrideWithValue(engine)],
  );
  final lifecycle = app.listen(modelLifecycleStateProvider, (_, _) {});
  while (lifecycle.read().value?.phase != ModelLifecyclePhase.ready) {
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }

  final temporary = await getTemporaryDirectory();
  final file = File(p.join(temporary.path, 'evaluation_$_run.jsonl'));
  // Continues where it was if Android closed the app.
  final finished = {
    if (file.existsSync())
      for (final line in file.readAsLinesSync())
        (jsonDecode(line) as Map)['id'],
  };
  final cases = [
    for (final test in evaluationCases(DateTime.now()))
      if (test.id.contains(_only)) test,
  ];
  final runner = EvaluationRunner(
    inference: app.read(inferenceCoordinatorProvider),
    temporary: temporary,
    recording: engine,
  );
  // Android pauses an app that is not on screen, which looks like a hang.
  var wasHidden = false;
  final visibility = AppLifecycleListener(onHide: () => wasHidden = true);
  for (final (index, test) in cases.indexed) {
    if (finished.contains(test.id)) continue;
    _status.value = '${index + 1} of ${cases.length}';
    var result = await _measure(runner, engine, test, () => wasHidden = false);
    while (wasHidden) {
      debugPrint('EVALUATION repeats ${test.id}: the app was not on screen');
      result = await _measure(runner, engine, test, () => wasHidden = false);
    }
    final line = jsonEncode({
      ...result.toJson(),
      'flags': _flags,
      'turns': engine.takeTurns(),
    });
    file.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
    debugPrint('EVALUATION ${index + 1}/${cases.length} ${test.id}');
  }
  visibility.dispose();
  await _keepScreenOn(false);
  _status.value = 'Finished';
  debugPrint('EVALUATION DONE');
}

/// Runs [test] while the app is on screen. [started] is called just before.
Future<EvaluationResult> _measure(
  EvaluationRunner runner,
  RecordingEngine engine,
  EvaluationCase test,
  void Function() started,
) async {
  while (WidgetsBinding.instance.lifecycleState == AppLifecycleState.hidden ||
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) {
    await Future<void>.delayed(const Duration(seconds: 1));
  }
  started();
  engine.takeTurns();
  return runner.run(test);
}
