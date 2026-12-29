import 'inference_budget_policy.dart';
import 'inference_token_estimator.dart';

enum InferenceBudgetFailureCode { promptExceedsBudget }

class InferenceBudgetFailure {
  const InferenceBudgetFailure({
    required this.code,
    required this.message,
    required this.estimatedTokens,
    required this.budgetTokens,
    this.diagnostics = const {},
  });

  final InferenceBudgetFailureCode code;
  final String message;
  final int estimatedTokens;
  final int budgetTokens;

  /// Safe diagnostics only: section kinds, counts, and estimates. Never prompt
  /// content or user data.
  final Map<String, Object?> diagnostics;
}

/// Shared, model-independent input budgeting for every request to the model.
class InferenceInputBudget {
  InferenceInputBudget({
    required this.policy,
    this.estimator = const InferenceTokenEstimator(),
  });

  final InferenceBudgetPolicy policy;
  final InferenceTokenEstimator estimator;

  int get budgetTokens => policy.effectiveInputBudgetTokens;

  /// Hard preflight check for an already assembled prompt.
  ///
  /// Returns null when the prompt is within budget, otherwise a typed failure
  /// whose diagnostics never include prompt content.
  InferenceBudgetFailure? validatePrompt(String prompt) {
    final estimated = estimator.estimate(prompt);
    if (estimated <= budgetTokens) return null;
    return InferenceBudgetFailure(
      code: InferenceBudgetFailureCode.promptExceedsBudget,
      message: 'Prompt estimate exceeds the input budget.',
      estimatedTokens: estimated,
      budgetTokens: budgetTokens,
      diagnostics: {'estimatedTokens': estimated, 'budgetTokens': budgetTokens},
    );
  }
}
