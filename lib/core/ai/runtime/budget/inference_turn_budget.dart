import 'dart:convert';
import 'dart:math';

import '../interfaces/inference_turn.dart';
import 'inference_input_budget.dart';

/// Applies the shared input budget to a whole structured turn: instruction,
/// declarations, history, calls, and results.
extension InferenceTurnBudget on InferenceInputBudget {
  /// [heldTokens] is the real size of everything before the last message, when
  /// the engine holds exactly that and has counted it.
  int estimateTurn(InferenceTurnRequest request, {int? heldTokens}) {
    final estimated = estimatePreface(request.preface);
    // A count far below the estimate would be a mistake, and too much text
    // would be sent because of it.
    final preface = heldTokens == null
        ? estimated
        : max(heldTokens, estimated ~/ 2);
    return preface + _estimateMessage(request.messages.last);
  }

  int estimatePreface(InferenceTurnPreface preface) {
    var total = estimator.estimate(preface.systemInstruction);
    for (final tool in preface.tools) {
      total += estimator.estimate(jsonEncode(tool.toJson()));
    }
    for (final message in preface.history) {
      total += _estimateMessage(message);
    }
    return total;
  }

  /// Returns null when [request] fits, otherwise a content-free failure.
  InferenceBudgetFailure? validateTurn(
    InferenceTurnRequest request, {
    int? heldTokens,
  }) => _validate(
        estimateTurn(request, heldTokens: heldTokens),
        messageCount: request.messages.length,
        toolCount: request.tools.length,
      );

  InferenceBudgetFailure? validatePreface(InferenceTurnPreface preface) =>
      _validate(
        estimatePreface(preface),
        messageCount: preface.history.length,
        toolCount: preface.tools.length,
      );

  InferenceBudgetFailure? _validate(
    int estimated, {
    required int messageCount,
    required int toolCount,
  }) {
    if (estimated <= budgetTokens) return null;
    return InferenceBudgetFailure(
      code: InferenceBudgetFailureCode.promptExceedsBudget,
      message: 'Structured turn estimate exceeds the input budget.',
      estimatedTokens: estimated,
      budgetTokens: budgetTokens,
      diagnostics: {
        'estimatedTokens': estimated,
        'budgetTokens': budgetTokens,
        'messageCount': messageCount,
        'toolCount': toolCount,
      },
    );
  }

  int _estimateMessage(InferenceMessage message) {
    return switch (message) {
      InferenceUserMessage(:final text) => estimator.estimate(text) + 4,
      InferenceModelMessage(:final text, :final toolCalls) =>
        estimator.estimate(text) +
            4 +
            _sum([
              for (final call in toolCalls)
                jsonEncode({'name': call.name, 'arguments': call.arguments}),
            ]),
      InferenceToolResultsMessage(:final results) =>
        4 +
            _sum([
              for (final result in results)
                jsonEncode({'name': result.name, 'response': result.response}),
            ]),
    };
  }

  int _sum(List<String> parts) =>
      parts.fold(0, (total, part) => total + estimator.estimate(part));
}
