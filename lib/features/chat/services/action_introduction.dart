import '../../../core/ai/agent/gateway/action_session.dart';

/// Stands in for the model's own first sentence when it did not write one.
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
