/// Lightweight, deterministic router that decides whether a message submitted
/// through the single Chat input should enter the existing Agent Task flow.
///
/// Design goals:
/// - Zero extra model latency for ordinary questions and conversation.
/// - Never creates a second agent loop: actionable requests delegate directly
///   to `ChatController.startAgentTask` -> `AgentCoordinator` -> `AgentRunner`
///   with `enableFilesystem: false`, preserving every existing permission,
///   understanding-approval, cancellation, and audit safeguard.
/// - Conceptual questions ("What is ...?", "Explain how ... works") stay on the
///   fast streaming Chat path unless they ask about the user's own data.
abstract final class AssistantRequestRouter {
  static final RegExp _urlPattern = RegExp(r'https?://\S+', caseSensitive: false);

  static final RegExp _conceptualQuestionPattern = RegExp(
    r'^(?:what\s+(?:is|are|was|were|does|did)|why\s+(?:is|are|does|do)|'
    r'how\s+(?:does|do|is|are|can\s+(?:i|you)\s+learn)|explain|define|describe|'
    r'tell\s+me\s+about|compare|difference\s+between)\b',
    caseSensitive: false,
  );

  static final RegExp _ambiguousRequestPattern = RegExp(
    r'^(?:please\s+)?(?:take\s+care\s+of|handle|deal\s+with|sort\s+out|fix)\s+my\b',
    caseSensitive: false,
  );

  static final RegExp _personalDataPattern = RegExp(
    r'\b(?:my|our|i\s+have|do\s+i\s+have)\s+(?:notes?|reminders?|todos?|to-dos?|'
    r'tasks?|events?|appointments?|schedule|calendar|agenda|spending|expenses?|'
    r'income|budget|transactions?|memor(?:y|ies))\b|'
    r'\b(?:notes?|reminders?|todos?|to-dos?|tasks?|events?|appointments?|'
    r'meetings?|expenses?|transactions?)\s+do\s+i\s+have\b',
    caseSensitive: false,
  );

  static final List<RegExp> _actionPatterns = [
    // Notes actions
    RegExp(
      r'\b(?:create|add|write|save|draft|make|take|new|update|edit|modify|'
      r'rename|delete|remove|find|search|list|show|read|open|summarize|organize)'
      r'\b.{0,30}\b(?:notes?|memo)\b',
      caseSensitive: false,
    ),
    // Scheduling / reminders / todos / calendar
    RegExp(
      r'\b(?:remind\s+me|set\s+(?:a\s+)?reminder)\b',
      caseSensitive: false,
    ),
    RegExp(
      r'\b(?:create|add|schedule|book|move|reschedule|update|edit|complete|'
      r'finish|mark|check\s+off|delete|remove|cancel|find|list|show|check|read|'
      r'plan)\b.{0,35}\b(?:events?|reminders?|todos?|to-dos?|tasks?|'
      r'appointments?|meetings?|schedule|calendar|agenda|week|day)\b',
      caseSensitive: false,
    ),
    // Research / web actions
    RegExp(
      r'^(?:please\s+)?(?:research|search\s+the\s+web|look\s+up|google|'
      r'browse|fetch\s+(?:the\s+)?(?:page|article|site))\b',
      caseSensitive: false,
    ),
    RegExp(
      r'\b(?:research|search\s+(?:online|the\s+web)|read\s+(?:this|the)\s+'
      r'(?:webpage|page|article|url|link))\b',
      caseSensitive: false,
    ),
    // Finance actions
    RegExp(
      r'\b(?:check|show|list|summarize|analyze|explain|calculate|track|log|add|'
      r'record|create|update|edit|delete|remove|set)\b.{0,35}\b(?:my\s+)?'
      r'(?:spending|expenses?|income|budgets?|transactions?|categor(?:y|ies)|'
      r'purchases?)\b',
      caseSensitive: false,
    ),
    // Memory actions
    RegExp(
      r'\b(?:remember\s+(?:that|this|to)|save\s+(?:this|that)\s+to\s+memory|'
      r'forget\s+(?:that|this|about)|update\s+my\s+memory|'
      r'what\s+do\s+you\s+remember|list\s+my\s+memor(?:y|ies))\b',
      caseSensitive: false,
    ),
  ];

  static final RegExp _followUpActionPattern = RegExp(
    r'^(?:please\s+)?(?:move|reschedule|update|edit|change|delete|remove|'
    r'complete|mark|finish|cancel|save|add|rename|open|read|summarize)\b'
    r'.{0,40}\b(?:it|that|this|them|those|these|first|second|third|last|one)\b',
    caseSensitive: false,
  );

  /// Returns `true` when [message] should enter the existing Agent Task path.
  static bool shouldStartAgentTask(
    String message, {
    bool hasRecentAgentContext = false,
  }) {
    final trimmed = message.trim();
    if (trimmed.isEmpty) return false;

    if (_urlPattern.hasMatch(trimmed)) return true;

    // Ambiguous requests ("Take care of my schedule") stay on the chat path
    // so the assistant asks what the user wants instead of guessing.
    if (_ambiguousRequestPattern.hasMatch(trimmed)) return false;

    // Personal-data queries ("what appointments do I have tomorrow?") must
    // route to tools even when phrased like a question.
    if (_personalDataPattern.hasMatch(trimmed)) return true;

    // Explicit action requests route before conceptual-question filtering,
    // except pure "Explain how budgeting works" style prompts.
    for (final pattern in _actionPatterns) {
      if (pattern.hasMatch(trimmed)) {
        if (_conceptualQuestionPattern.hasMatch(trimmed) &&
            !trimmed.toLowerCase().contains('my ')) {
          return false;
        }
        return true;
      }
    }

    if (hasRecentAgentContext && _followUpActionPattern.hasMatch(trimmed)) {
      return true;
    }

    return false;
  }
}
