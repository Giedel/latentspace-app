/// Roles persisted for conversation messages.
abstract final class ConversationRole {
  static const user = 'user';
  static const assistant = 'assistant';

  static const all = <String>{user, assistant};
}

/// Lifecycle states persisted for conversation messages.
abstract final class ConversationMessageStatus {
  static const generating = 'generating';
  static const completed = 'completed';
  static const cancelled = 'cancelled';
  static const failed = 'failed';

  static const all = <String>{generating, completed, cancelled, failed};

  /// States that are safe to include in normal AI conversation context.
  static const contextEligible = <String>{completed};

  static bool isTerminal(String status) => status != generating;
}
