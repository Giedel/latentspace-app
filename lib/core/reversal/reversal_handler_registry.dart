import 'reversal_handler.dart';

/// Resolves one unambiguous [ReversalHandler] per journal domain.
///
/// Registration rejects a second handler for the same domain, so selection
/// never depends on iteration order.
class ReversalHandlerRegistry {
  ReversalHandlerRegistry(Iterable<ReversalHandler> handlers) {
    for (final handler in handlers) {
      if (_handlers.containsKey(handler.domain)) {
        throw ArgumentError(
          'Duplicate reversal handler for domain "${handler.domain}"',
        );
      }
      _handlers[handler.domain] = handler;
    }
  }

  final Map<String, ReversalHandler> _handlers = {};

  /// The handler registered for [domain], or null when none is registered.
  ReversalHandler? handlerFor(String domain) => _handlers[domain];
}
