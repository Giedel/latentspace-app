enum AssistantIntentCategory {
  conversation,
  information,
  action,
  ambiguous,
  mixed,
}

class AssistantIntent {
  const AssistantIntent({
    required this.category,
    required this.outcome,
    required this.actions,
    required this.entities,
    required this.parameters,
    required this.missing,
    required this.confidence,
    required this.references,
    required this.capabilities,
    required this.clarificationNeeded,
    required this.executionAuthorized,
    required this.negativeOrRejected,
    this.isSafeFallback = false,
  });

  final AssistantIntentCategory category;
  final String outcome;
  final List<String> actions;
  final Map<String, Object?> entities;
  final Map<String, Object?> parameters;
  final List<String> missing;
  final double confidence;
  final List<String> references;
  final List<String> capabilities;
  final bool clarificationNeeded;
  final bool executionAuthorized;
  final bool negativeOrRejected;
  final bool isSafeFallback;
}
