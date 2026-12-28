import '../../../core/ai/agent/gateway/action_session.dart';

/// The first sentence of a reply that needs app data, shown while it works.
///
/// The app writes it because the model often skips it, and because it must not
/// promise a result.
String introduceActions(ActionSession actions) {
  final verb = actions.startsWithLookup ? 'check' : 'work on';
  return switch (actions.firstDomain) {
    'planner' => "Got it! I'll $verb your schedule.",
    'library' => "Got it! I'll $verb your notes.",
    'finances' => "Got it! I'll $verb your finances.",
    'memory' => "Got it! I'll $verb what I remember.",
    'research' => "Got it! I'll look online.",
    'navigation' => "Got it! I'll open that page.",
    _ => 'Got it! Give me a moment.',
  };
}
