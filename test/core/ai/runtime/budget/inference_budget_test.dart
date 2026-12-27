import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/runtime/budget/inference_budget_policy.dart';
import 'package:latentspace/core/ai/runtime/budget/inference_input_budget.dart';
import 'package:latentspace/core/ai/runtime/budget/inference_token_estimator.dart';

void main() {
  group('InferenceBudgetPolicy', () {
    test('defaults to 4096 input limit, 256 margin, and 3840 estimate', () {
      final policy = InferenceBudgetPolicy();
      expect(policy.inputLimitTokens, 4096);
      expect(policy.safetyMarginTokens, 256);
      expect(policy.effectiveInputBudgetTokens, 3840);
      expect(policy.limitMode, InferenceLimitMode.separateInputAndOutput);
      expect(policy.outputReserveTokens, 0);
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

    test('keeps protected sections and drops/compacts lower priority ones', () {
      final budget = InferenceInputBudget(
        policy: InferenceBudgetPolicy(
          inputLimitTokens: 180,
          safetyMarginTokens: 20,
        ),
        estimator: estimator,
      );
      const protectedContent = 'Keep safety rules and user request.';
      final result = budget.plan([
        const InferencePromptSection(
          kind: InferencePromptSectionKind.safetyGuidance,
          content: protectedContent,
          isProtected: true,
          priority: 100,
        ),
        InferencePromptSection(
          kind: InferencePromptSectionKind.applicationKnowledge,
          content: 'knowledge ${'x' * 500}',
          compactContent: 'short knowledge',
          priority: 20,
        ),
        InferencePromptSection(
          kind: InferencePromptSectionKind.memory,
          content: 'memory ${'y' * 500}',
          priority: 10,
        ),
      ]);

      expect(result, isA<InferenceBudgetSuccess>());
      final plan = (result as InferenceBudgetSuccess).plan;
      expect(plan.estimatedTokens, lessThanOrEqualTo(160));
      expect(
        plan.sections.map((section) => section.kind),
        contains(InferencePromptSectionKind.safetyGuidance),
      );
      expect(
        plan.sections.any((section) => section.content == 'short knowledge'),
        isTrue,
      );
      expect(
        plan.sections.any(
          (section) => section.kind == InferencePromptSectionKind.memory,
        ),
        isFalse,
      );
      expect(plan.wasTrimmed, isTrue);
    });

    test(
      'falls back to a protected section compact form before failing',
      () {
        final budget = InferenceInputBudget(
          policy: InferenceBudgetPolicy(
            inputLimitTokens: 120,
            safetyMarginTokens: 20,
          ),
          estimator: estimator,
        );
        final oversized = 'Protected rules ${'x' * 300}';
        final result = budget.plan([
          const InferencePromptSection(
            kind: InferencePromptSectionKind.safetyGuidance,
            content: 'Safety rules apply.',
            isProtected: true,
          ),
          InferencePromptSection(
            kind: InferencePromptSectionKind.toolInstructions,
            content: oversized,
            compactContent: 'compact tool schema',
            isProtected: true,
          ),
          InferencePromptSection(
            kind: InferencePromptSectionKind.memory,
            content: 'memory ${'y' * 300}',
          ),
        ]);

        expect(result, isA<InferenceBudgetSuccess>());
        final plan = (result as InferenceBudgetSuccess).plan;
        expect(plan.wasTrimmed, isTrue);
        expect(plan.text, contains('compact tool schema'));
        expect(plan.text, isNot(contains(oversized)));
        expect(
          plan.estimatedTokens,
          lessThanOrEqualTo(budget.budgetTokens),
        );
      },
    );

    test(
      'fails when compacted protected minimum still exceeds budget',
      () {
        final budget = InferenceInputBudget(
          policy: InferenceBudgetPolicy(
            inputLimitTokens: 60,
            safetyMarginTokens: 20,
          ),
          estimator: estimator,
        );
        final result = budget.plan([
          InferencePromptSection(
            kind: InferencePromptSectionKind.toolInstructions,
            content: 'full ${'x' * 300}',
            compactContent: 'still too large ${'y' * 200}',
            isProtected: true,
          ),
        ]);

        expect(result, isA<InferenceBudgetFailure>());
        final failure = result as InferenceBudgetFailure;
        expect(
          failure.code,
          InferenceBudgetFailureCode.protectedContentExceedsBudget,
        );
        expect(
          failure.diagnostics.values.join(' '),
          isNot(contains('still too large')),
        );
      },
    );

    test('returns typed failure when protected minimum exceeds budget', () {
      final budget = InferenceInputBudget(
        policy: InferenceBudgetPolicy(
          inputLimitTokens: 100,
          safetyMarginTokens: 20,
        ),
        estimator: estimator,
      );
      final secret = 'sensitive-${'z' * 400}';
      final result = budget.plan([
        InferencePromptSection(
          kind: InferencePromptSectionKind.userRequest,
          content: secret,
          isProtected: true,
          priority: 100,
        ),
      ]);

      expect(result, isA<InferenceBudgetFailure>());
      final failure = result as InferenceBudgetFailure;
      expect(
        failure.code,
        InferenceBudgetFailureCode.protectedContentExceedsBudget,
      );
      expect(failure.budgetTokens, 80);
      expect(failure.diagnostics.values.join(' '), isNot(contains(secret)));
      expect(
        failure.diagnostics['protectedSectionKinds'],
        contains('userRequest'),
      );
    });

    test('plan never exceeds budget across varied limits', () {
      for (final limit in [120, 200, 400, 1000, 4096]) {
        final budget = InferenceInputBudget(
          policy: InferenceBudgetPolicy(
            inputLimitTokens: limit,
            safetyMarginTokens: 20,
          ),
          estimator: estimator,
        );
        final result = budget.plan([
          const InferencePromptSection(
            kind: InferencePromptSectionKind.safetyGuidance,
            content: 'Safety and approval rules apply.',
            isProtected: true,
            priority: 100,
          ),
          for (var i = 0; i < 8; i++)
            InferencePromptSection(
              kind: InferencePromptSectionKind.conversationContext,
              content: 'old message $i ${'w' * 60}',
              priority: 5,
            ),
        ]);
        if (result is InferenceBudgetSuccess) {
          expect(
            result.plan.estimatedTokens,
            lessThanOrEqualTo(budget.policy.effectiveInputBudgetTokens),
          );
          expect(
            result.plan.sections.map((section) => section.kind),
            contains(InferencePromptSectionKind.safetyGuidance),
          );
        } else {
          expect(result, isA<InferenceBudgetFailure>());
        }
      }
    });

    test(
      'validatePrompt rejects oversized strings without echoing content',
      () {
        final budget = InferenceInputBudget(
          policy: InferenceBudgetPolicy(
            inputLimitTokens: 100,
            safetyMarginTokens: 20,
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
