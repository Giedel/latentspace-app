import 'dart:async';

import 'tools/tool_cancellation.dart';

/// Manages per-task cancellation state and racing for [AgentRunner].
///
/// Centralizes the cancellation flag, cooperative [ToolCancellation] token,
/// and race completer so task orchestration code does not manipulate those
/// primitives directly.
class CancellationManager {
  bool _isRequested = false;
  Completer<void>? _cancelCompleter;
  ToolCancellation? _activeCancellation;

  /// Whether cancellation has been requested for the active task.
  bool get isRequested => _isRequested;

  /// Whether the active task's [ToolCancellation] token has been cancelled.
  bool get isTokenCancelled => _activeCancellation?.isCancelled ?? false;

  /// The active task's cooperative cancellation token, or `null` when idle.
  ///
  /// Callers should pass this token to `ToolContext` and must not call
  /// `cancel()` or `dispose()` on it directly; use [cancel] and [reset] so
  /// all cancellation state stays synchronized.
  ToolCancellation? get activeCancellation => _activeCancellation;

  /// Starts a fresh cancellation lifecycle for a new task.
  ///
  /// Any leftover state from a previous task is safely torn down first.
  void begin() {
    reset();
    _cancelCompleter = Completer<void>();
    _activeCancellation = ToolCancellation();
  }

  /// Requests cancellation of the active task.
  ///
  /// Idempotent: subsequent calls after the first request are no-ops.
  void cancel() {
    if (_isRequested) return;
    _isRequested = true;
    _activeCancellation?.cancel();
    final completer = _cancelCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  /// Throws [TaskCancelledSignal] if cancellation has been requested.
  void throwIfCancelled() {
    if (_isRequested) {
      throw const TaskCancelledSignal();
    }
  }

  /// Races [future] against the active task's cancellation signal.
  ///
  /// Always observes [future]'s error, even when cancellation wins: a losing
  /// future must never surface as an unhandled async error. Never replaces
  /// the task's cancellation completer, so a cancellation requested before
  /// entering this method still resolves immediately.
  Future<T> raceWithCancel<T>(Future<T> future) async {
    final cancelCompleter = _cancelCompleter;
    if (cancelCompleter == null) {
      throwIfCancelled();
      return future;
    }
    final outcome = await Future.any<Object?>([
      future.then<Object?>(
        (value) => _RaceOutcome<T>.value(value),
        onError: (Object error, StackTrace stackTrace) =>
            _RaceOutcome<T>.error(error, stackTrace),
      ),
      cancelCompleter.future.then((_) => const TaskCancelledSignal()),
    ]);
    if (outcome is TaskCancelledSignal || _isRequested) {
      throw const TaskCancelledSignal();
    }
    final settled = outcome as _RaceOutcome<T>;
    final error = settled.error;
    if (error != null) {
      Error.throwWithStackTrace(error, settled.stackTrace!);
    }
    return settled.value as T;
  }

  /// Tears down cancellation state when a task finishes.
  void reset() {
    _isRequested = false;
    _cancelCompleter = null;
    _activeCancellation?.dispose();
    _activeCancellation = null;
  }
}

/// Internal control-flow signal thrown when an active agent task is cancelled.
class TaskCancelledSignal implements Exception {
  const TaskCancelledSignal();
}

/// Captures a raced future's value or error without losing the error when
/// cancellation wins the race.
class _RaceOutcome<T> {
  const _RaceOutcome.value(this.value) : error = null, stackTrace = null;

  const _RaceOutcome.error(this.error, this.stackTrace) : value = null;

  final T? value;
  final Object? error;
  final StackTrace? stackTrace;
}
