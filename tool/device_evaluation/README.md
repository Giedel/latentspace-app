# Device evaluation

Sends a fixed set of everyday requests through the real chat, model, and tools on a
phone, and records whether each result was right and how long it took.

It does not use the user's data. The database is in memory, files go to a temporary
folder that is deleted after each request, notifications are not scheduled, and the web
is replaced by two fixed pages.

- `evaluation_cases.dart`: the requests and what a correct result looks like.
- `evaluation_steps.dart`: requests that need several steps. Each has its own data.
- `evaluation_failure.dart`: a tool that saves and then reports an error.
- `evaluation_world.dart`: the made-up data each request starts from.
- `evaluation_case.dart`: scoring. A change nobody asked for is a wrong change.
- `evaluation_runner.dart`: runs one request. Permission questions are answered at once.
- `recording_engine.dart`: keeps what the model said in each turn.
- `main.dart`: the test app. It continues where it was if Android closes it.

## Run it

The test app replaces the installed app but keeps its data. Install the normal build
again afterwards.

```sh
flutter build apk --debug -t tool/device_evaluation/main.dart --dart-define=EVAL_RUN=1
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

Open the app and leave it open. It keeps the screen on until it has finished. Then read the results, one JSON line per request, and
delete them:

```sh
adb exec-out run-as com.latentspace.app cat cache/evaluation_1.jsonl
adb shell run-as com.latentspace.app rm cache/evaluation_1.jsonl
```

`--dart-define=EVAL_ONLY=delete/` runs only the requests whose id contains that text.

`--dart-define=EVAL_ONLY=steps/` runs only the five requests in several steps. Each may take up
to ten minutes. Nothing here depends on the new agent engine: the commit that added them can be
applied to the version before it, and the same rules then score both.

The model does not always answer the same way, so run the set more than once before
comparing results.
