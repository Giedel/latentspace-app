/// Configurable, model-independent inference input-budget policy.
///
/// The defaults reflect the observed native runtime behavior: an input-token
/// limit of 4096 with a 256-token safety margin and a 3840 estimated input
/// budget. Output reserve is only subtracted when the configured runtime
/// treats input and output tokens as one shared limit; separate input/output
/// limits do not pay the reserve out of the input budget.
class InferenceBudgetPolicy {
  InferenceBudgetPolicy({
    this.inputLimitTokens = 4096,
    this.safetyMarginTokens = 256,
    this.limitMode = InferenceLimitMode.separateInputAndOutput,
    this.outputReserveTokens = 0,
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
