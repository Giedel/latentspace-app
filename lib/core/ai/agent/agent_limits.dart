/// How much one request may take. Counted over the whole request, including
/// its first turn.
///
/// The values are starting points, see docs/architecture/AGENT_ENGINE.md.
class AgentLimits {
  const AgentLimits({
    this.modelTurns = 24,
    this.actions = 20,
    this.turnsWithoutProgress = 6,
  }) : assert(modelTurns > 0 && actions > 0 && turnsWithoutProgress > 0);

  /// Bounds time. Opening an area costs a turn, so this bounds openings too.
  final int modelTurns;

  /// Actions that ran, lookups included. Bounds work and changes.
  final int actions;

  /// Turns in a row that neither ran an action nor brought back text that was
  /// missing. Stops going in circles.
  final int turnsWithoutProgress;
}

/// Why a request was stopped before the assistant finished it.
enum AgentLimit {
  modelTurns(_tooLong),
  actions(_tooLong),
  turnsWithoutProgress(
    'The assistant got stuck, so this request was not finished.',
  );

  const AgentLimit(this.reason);

  static const _tooLong =
      'This request needed more steps than allowed, so it was not finished.';

  /// Shown to the user and stored with the task.
  final String reason;
}
