import 'dart:convert';

/// Deterministic, conservative prompt-size estimator.
///
/// The runtime interface has no tokenizer, so this is an estimate rather than
/// an exact token count. It deliberately over-estimates typical English and
/// JSON content and uses both UTF-8 byte length and rune count to stay
/// conservative for multi-byte scripts and symbols. Actual token counts vary
/// by model tokenizer, language, formatting, and special tokens.
class InferenceTokenEstimator {
  const InferenceTokenEstimator();

  /// Conservative estimate for one string, including a small per-block
  /// overhead for framing/special tokens.
  int estimate(String text) {
    if (text.isEmpty) return 0;
    final bytes = utf8.encode(text).length;
    final runes = text.runes.length;
    final byteBased = (bytes + 2) ~/ 3;
    final runeBased = (runes + 1) ~/ 2;
    return 4 + (byteBased > runeBased ? byteBased : runeBased);
  }
}
