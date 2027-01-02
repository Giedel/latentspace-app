/// Configurable, model-independent inference input-budget policy.
///
/// LiteRT-LM has one limit for input and output together (`maxNumTokens`), which
/// is 4096 tokens here. The defaults keep 256 of them for the answer and 256 as
/// a safety margin, because sizes are estimated. That leaves 3584 for the input.
///
/// A runtime with separate limits does not pay the reserve out of its input.
class InferenceBudgetPolicy {
  InferenceBudgetPolicy({
    this.inputLimitTokens = 4096,
    this.safetyMarginTokens = 256,
    this.limitMode = InferenceLimitMode.sharedTotalLimit,
    this.outputReserveTokens = 256,
  }) {
    if (inputLimitTokens < 0) {
      throw ArgumentError.value(
        inputLimitTokens,
        'inputLimitTokens',
        'Must not be negative',
      );
    }
    if (safetyMarginTokens < 0) {
      throw ArgumentError.value(
        safetyMarginTokens,
        'safetyMarginTokens',
        'Must not be negative',
      );
    }
    if (outputReserveTokens < 0) {
      throw ArgumentError.value(
        outputReserveTokens,
        'outputReserveTokens',
        'Must not be negative',
      );
    }
  }

  final int inputLimitTokens;
  final int safetyMarginTokens;
  final InferenceLimitMode limitMode;
  final int outputReserveTokens;

  int get effectiveInputBudgetTokens {
    var budget = inputLimitTokens - safetyMarginTokens;
    if (limitMode == InferenceLimitMode.sharedTotalLimit) {
      budget -= outputReserveTokens;
    }
    return budget < 0 ? 0 : budget;
  }
}

/// How the active runtime accounts for output tokens.
enum InferenceLimitMode {
  /// Input and output have separate limits, so the reserve does not reduce the
  /// input budget.
  separateInputAndOutput,

  /// Input and output share one limit, so the configured reserve is held back.
  sharedTotalLimit,
}
