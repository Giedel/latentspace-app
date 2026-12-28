import 'dart:developer' as developer;

/// Process-local monotonic milestones for startup diagnostics.
///
/// Events contain only fixed names and elapsed durations. [mark] is
/// idempotent so a rebuilt widget or repeated provider read cannot inflate a
/// milestone count.
class StartupTiming {
  StartupTiming() {
    _stopwatch.start();
  }

  final Stopwatch _stopwatch = Stopwatch();
  final Set<String> _marked = {};

  void mark(String event, {String? outcome, int? durationMs}) {
    if (!_marked.add(event)) return;
    developer.log(
      'event=$event elapsedMs=${_stopwatch.elapsedMilliseconds}'
      '${durationMs == null ? '' : ' durationMs=$durationMs'}'
      '${outcome == null ? '' : ' outcome=$outcome'}',
      name: 'latentspace.startup',
    );
  }
}
