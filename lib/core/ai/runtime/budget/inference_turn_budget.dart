import 'dart:convert';

import '../interfaces/inference_turn.dart';
import 'inference_input_budget.dart';

/// Applies the shared input budget to a whole structured turn: instruction,
/// declarations, history, calls, and results.
extension InferenceTurnBudget on InferenceInputBudget {
  int estimateTurn(InferenceTurnRequest request) =>
      estimatePreface(request.preface) +
      _estimateMessage(request.messages.last);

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
  InferenceBudgetFailure? validateTurn(InferenceTurnRequest request) =>
      _validate(
        estimateTurn(request),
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

  /// Shortens [request] until it fits, or returns null when it cannot.
  ///
  /// Old conversation goes first, then the bodies of older tool results. The
  /// instruction, declarations, current request, and latest message are never
  /// changed. Callers trim memory, which lives in the instruction.
  InferenceTurnRequest? fitTurn(InferenceTurnRequest request) {
    final messages = [...request.messages];
    InferenceTurnRequest current() => request.copyWithMessages(messages);

    while (validateTurn(current()) != null) {
      // Drop one whole past exchange so results never lose their calls.
      final nextRequest = messages.indexWhere(
        (message) => message is InferenceUserMessage && !message.isFromApp,
        1,
      );
      if (nextRequest == -1) break;
      messages.removeRange(0, nextRequest);
    }

    for (var i = 0; i < messages.length - 1; i++) {
      if (validateTurn(current()) == null) break;
      final message = messages[i];
      if (message is InferenceToolResultsMessage) {
        messages[i] = InferenceToolResultsMessage([
          for (final result in message.results) _withoutBody(result),
        ]);
      }
    }

    final fitted = current();
    return validateTurn(fitted) == null ? fitted : null;
  }

  /// Keeps whether the action worked, so the model cannot misremember it.
  InferenceToolResult _withoutBody(InferenceToolResult result) {
    return InferenceToolResult(
      name: result.name,
      response: {
        for (final key in const ['status', 'error'])
          if (result.response.containsKey(key)) key: result.response[key],
        'omitted': 'Older result removed to save space.',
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
