/// How a tool's completed actions can be undone after a cancelled task.
///
/// This is a static declaration made by each tool, not a runtime outcome.
/// It tells cancellation cleanup what to expect; the domain action journal and
/// file snapshots record what actually happened.
enum ToolReversibility {
  /// The tool only reads. Nothing durable changes, so there is nothing to
  /// reverse.
  noSideEffects,

  /// Every successful mutation records enough durable state (a journal entry
  /// or a file snapshot) to restore the prior state, and reversal can verify
  /// that the recorded state is still current before changing anything.
  reversible,

  /// The action can sometimes be undone, but reversal depends on conditions
  /// that must be checked at reversal time, such as the operation variant, a
  /// missing prior-state record, or external confirmation.
  conditionallyReversible,

  /// The completed action cannot be undone. It is kept and reported honestly.
  irreversible,
}
