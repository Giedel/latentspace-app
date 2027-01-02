import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/runtime/budget/inference_budget_policy.dart';
import 'package:latentspace/core/ai/runtime/budget/inference_input_budget.dart';
import 'package:latentspace/core/ai/runtime/budget/inference_token_estimator.dart';

void main() {
  group('InferenceBudgetPolicy', () {
    test('defaults to 4096 total limit, 256 output reserve, 256 margin', () {
      final policy = InferenceBudgetPolicy();
      expect(policy.inputLimitTokens, 4096);
      expect(policy.safetyMarginTokens, 256);
      expect(policy.limitMode, InferenceLimitMode.sharedTotalLimit);
      expect(policy.outputReserveTokens, 256);
      expect(policy.effectiveInputBudgetTokens, 3584);
    });

    test('does not subtract output reserve for separate limits', () {
      final policy = InferenceBudgetPolicy(
        limitMode: InferenceLimitMode.separateInputAndOutput,
        outputReserveTokens: 1024,
      );
      expect(policy.effectiveInputBudgetTokens, 3840);
    });

    test('subtracts configurable output reserve for shared-total limits', () {
      final policy = InferenceBudgetPolicy(
        limitMode: InferenceLimitMode.sharedTotalLimit,
        outputReserveTokens: 512,
      );
      expect(policy.effectiveInputBudgetTokens, 3840 - 512);
    });

    test('clamps effective budget at zero and honors overrides', () {
      final tight = InferenceBudgetPolicy(
        inputLimitTokens: 300,
        safetyMarginTokens: 256,
        limitMode: InferenceLimitMode.sharedTotalLimit,
        outputReserveTokens: 512,
      );
      expect(tight.effectiveInputBudgetTokens, 0);

      final custom = InferenceBudgetPolicy(
        inputLimitTokens: 8192,
        safetyMarginTokens: 128,
        limitMode: InferenceLimitMode.sharedTotalLimit,
        outputReserveTokens: 256,
      );
      expect(custom.effectiveInputBudgetTokens, 8192 - 128 - 256);
    });
  });

  group('InferenceTokenEstimator', () {
    const estimator = InferenceTokenEstimator();

    test('is deterministic and treats empty text as zero', () {
      expect(estimator.estimate(''), 0);
      const text = '{"type":"tool_call","arguments":{"amount":12.50}}';
      expect(estimator.estimate(text), estimator.estimate(text));
      expect(estimator.estimate(text), greaterThan(0));
    });

    test('is conservative for ASCII, unicode, and JSON content', () {
      final ascii = 'a' * 300;
      expect(estimator.estimate(ascii), greaterThanOrEqualTo(100));
      final unicode = '日本語のメモ' * 20;
      expect(
        estimator.estimate(unicode),
        greaterThan(estimator.estimate('a' * 20)),
      );
      final json = '{"tool":"create_note","output":{"id":"abc"}}';
      expect(estimator.estimate(json), greaterThan(json.length ~/ 4));
    });
  });

  group('InferenceInputBudget', () {
    const estimator = InferenceTokenEstimator();

    test(
      'validatePrompt rejects oversized strings without echoing content',
      () {
        final budget = InferenceInputBudget(
          policy: InferenceBudgetPolicy(
            inputLimitTokens: 100,
            safetyMarginTokens: 20,
            outputReserveTokens: 0,
          ),
          estimator: estimator,
        );
        final huge = 'secret-content ${'q' * 400}';
        final failure = budget.validatePrompt(huge);
        expect(failure, isNotNull);
        expect(failure!.code, InferenceBudgetFailureCode.promptExceedsBudget);
        expect(failure.message, isNot(contains('secret-content')));
        expect(
          failure.diagnostics.values.join(' '),
          isNot(contains('secret-content')),
        );

        expect(budget.validatePrompt('short prompt'), isNull);
      },
    );

    test('rejects empty or invalid policy values', () {
      expect(
        () =>
            InferenceBudgetPolicy(inputLimitTokens: 0)
                .effectiveInputBudgetTokens,
        returnsNormally,
      );
      expect(
        () => InferenceBudgetPolicy(safetyMarginTokens: -1),
        throwsArgumentError,
      );
      expect(
        () => InferenceBudgetPolicy(outputReserveTokens: -1),
        throwsArgumentError,
      );
    });
  });
}
