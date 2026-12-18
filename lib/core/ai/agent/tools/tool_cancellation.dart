import 'dart:async';

import 'tool_exceptions.dart';

/// Cooperative cancellation signal owned by exactly one agent task.
///
/// A token is created per `AgentRunner.runTask` invocation, handed to running
/// tools through [ToolContext], cancelled when the user cancels, and disposed
/// after every running tool has settled.
///
/// Cancellation and disposal are distinct:
/// - [whenCancelled] completes only when [cancel] is called.
/// - [whenDisposed] completes only when [dispose] is called, which is not a
///   cancellation.
/// - [cancel] after [dispose] is a no-op, so a stale token can never affect a
///   newer task.
class ToolCancellation {
  final Completer<void> _cancelled = Completer<void>();
  final Completer<void> _disposed = Completer<void>();
  bool _isCancelled = false;
  bool _isDisposed = false;

  bool get isCancelled => _isCancelled;

  bool get isDisposed => _isDisposed;

  /// Completes only when [cancel] is called, never on [dispose].
  Future<void> get whenCancelled => _cancelled.future;

  /// Completes only when [dispose] is called.
  Future<void> get whenDisposed => _disposed.future;

  /// Requests cancellation. Idempotent, and a no-op after [dispose].
  void cancel() {
    if (_isCancelled || _isDisposed) return;
    _isCancelled = true;
    _cancelled.complete();
  }

  /// Releases the token after its task and tools have settled.
  ///
  /// Idempotent. It does not complete [whenCancelled] and does not clear a
  /// cancellation that already happened.
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _disposed.complete();
  }

  /// Throws [ToolCancelledException] only when the token was cancelled.
  ///
  /// Disposal alone never throws.
  void throwIfCancelled() {
    if (_isCancelled) {
      throw const ToolCancelledException();
    }
  }

  /// Rejects both a cancelled and a disposed token.
  ///
  /// Cancellation keeps its own exception type; disposal is reported as an
  /// execution failure so it is never mistaken for a cancellation.
  void throwIfUnavailable() {
    throwIfCancelled();
    if (_isDisposed) {
      throw const ToolExecutionException(
        'Tool execution is no longer available',
      );
    }
  }
}
