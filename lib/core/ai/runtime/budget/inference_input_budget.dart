import 'inference_budget_policy.dart';
import 'inference_token_estimator.dart';

/// Kinds of prompt sections used for deterministic trimming.
enum InferencePromptSectionKind {
  safetyGuidance,
  toolInstructions,
  approvedUnderstanding,
  responseFormat,
  userRequest,
  userCorrections,
  parseFeedback,
  applicationKnowledge,
  currentPage,
  memory,
  conversationContext,
  observations,
  other,
}

/// One typed prompt section with trimming priority.
class InferencePromptSection {
  const InferencePromptSection({
    required this.kind,
    required this.content,
    this.title,
    this.isProtected = false,
    this.priority = 0,
    this.compactContent,
    this.fitContent,
  });

  final InferencePromptSectionKind kind;
  final String content;
  final String? title;
  final bool isProtected;
  final int priority;
  final String? compactContent;

  /// Shortens the content to at most the given number of characters, for a
  /// section that is worth more than [compactContent] when there is room.
  final String Function(int maxChars)? fitContent;

  InferencePromptSection copyWithContent(String next) {
    return InferencePromptSection(
      kind: kind,
      content: next,
      title: title,
      isProtected: isProtected,
      priority: priority,
      compactContent: compactContent,
      fitContent: fitContent,
    );
  }
}

enum InferenceBudgetFailureCode {
  protectedContentExceedsBudget,
  promptExceedsBudget,
}

sealed class InferenceBudgetOutcome {
  const InferenceBudgetOutcome();
}

class InferenceBudgetSuccess extends InferenceBudgetOutcome {
  const InferenceBudgetSuccess(this.plan);

  final InferencePromptPlan plan;
}

class InferenceBudgetFailure extends InferenceBudgetOutcome {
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

/// Kept sections and rendering produced by [InferenceInputBudget.plan].
class InferencePromptPlan {
  const InferencePromptPlan({
    required this.sections,
    required this.text,
    required this.estimatedTokens,
    required this.budgetTokens,
    required this.droppedKinds,
    required this.wasTrimmed,
  });

  final List<InferencePromptSection> sections;
  final String text;
  final int estimatedTokens;
  final int budgetTokens;
  final List<InferencePromptSectionKind> droppedKinds;
  final bool wasTrimmed;
}

/// Shared, model-independent input budgeting for every prompt path.
///
/// Protected sections are never dropped. When the full protected set does not
/// fit, a protected section may fall back to its declared compact form; if the
/// compacted protected minimum still cannot fit, planning fails with safe
/// diagnostics instead of calling the engine. Optional sections are considered
/// by descending priority and may also fall back to their compact form before
/// being dropped. A section with [InferencePromptSection.fitContent] is first
/// shortened to the room that is left, minus the compact form of the others of
/// its kind.
class InferenceInputBudget {
  InferenceInputBudget({
    required this.policy,
    this.estimator = const InferenceTokenEstimator(),
  });

  final InferenceBudgetPolicy policy;
  final InferenceTokenEstimator estimator;

  int get budgetTokens => policy.effectiveInputBudgetTokens;

  InferenceBudgetOutcome plan(List<InferencePromptSection> sections) {
    final indexed = sections.asMap().entries.toList(growable: false);
    final protectedEntries = indexed
        .where((entry) => entry.value.isProtected)
        .toList(growable: false);
    final protectedKinds = <String>[
      for (final entry in protectedEntries) entry.value.kind.name,
    ];
    final protectedContent = <int, String>{
      for (final entry in protectedEntries) entry.key: entry.value.content,
    };
    var protectedEstimate = _estimateProtected(
      protectedEntries,
      protectedContent,
    );
    var trimmed = false;

    if (protectedEstimate > budgetTokens) {
      final compactable =
          [
            for (final entry in protectedEntries)
              if (entry.value.compactContent != null) entry,
          ]..sort((a, b) {
            final savingsA = _compactionSavings(a.value);
            final savingsB = _compactionSavings(b.value);
            final savings = savingsB.compareTo(savingsA);
            return savings != 0 ? savings : a.key.compareTo(b.key);
          });
      for (final entry in compactable) {
        if (protectedEstimate <= budgetTokens) break;
        final section = entry.value;
        final compact = section.compactContent!;
        final fullCost = _estimateSection(section, section.content);
        final compactCost = _estimateSection(section, compact);
        if (compactCost >= fullCost) continue;
        protectedContent[entry.key] = compact;
        protectedEstimate += compactCost - fullCost;
        trimmed = true;
      }
    }

    if (protectedEstimate > budgetTokens) {
      return InferenceBudgetFailure(
        code: InferenceBudgetFailureCode.protectedContentExceedsBudget,
        message: 'Required prompt content exceeds the input budget.',
        estimatedTokens: protectedEstimate,
        budgetTokens: budgetTokens,
        diagnostics: {
          'protectedSectionKinds': protectedKinds.join(','),
          'protectedEstimatedTokens': protectedEstimate,
          'budgetTokens': budgetTokens,
        },
      );
    }

    var remaining = budgetTokens - protectedEstimate;
    final selected = <int, InferencePromptSection>{};
    for (final entry in protectedEntries) {
      final content = protectedContent[entry.key]!;
      selected[entry.key] = content == entry.value.content
          ? entry.value
          : entry.value.copyWithContent(content);
    }

    final optional = indexed.where((entry) => !entry.value.isProtected).toList()
      ..sort((a, b) {
        final priority = b.value.priority.compareTo(a.value.priority);
        return priority != 0 ? priority : a.key.compareTo(b.key);
      });
    final droppedKinds = <InferencePromptSectionKind>[];
    for (final (index, entry) in optional.indexed) {
      final section = entry.value;
      final fitted = _fit(
        section,
        remaining - _compactCost(optional.skip(index + 1), section.kind),
      );
      final candidates = <String>[
        fitted ?? section.content,
        if (section.compactContent != null) section.compactContent!,
      ];
      var chosen = false;
      for (final candidate in candidates) {
        final cost = _estimateSection(section, candidate);
        if (cost <= remaining) {
          selected[entry.key] = section.copyWithContent(candidate);
          remaining -= cost;
          if (candidate != section.content) trimmed = true;
          chosen = true;
          break;
        }
      }
      if (!chosen) {
        droppedKinds.add(section.kind);
        trimmed = true;
      }
    }

    final ordered = selected.keys.toList()..sort();
    final kept = [for (final index in ordered) selected[index]!];
    final text = _render(kept);
    final estimated = kept.fold<int>(
      0,
      (sum, section) => sum + _estimateSection(section, section.content),
    );
    return InferenceBudgetSuccess(
      InferencePromptPlan(
        sections: List.unmodifiable(kept),
        text: text,
        estimatedTokens: estimated,
        budgetTokens: budgetTokens,
        droppedKinds: List.unmodifiable(droppedKinds),
        wasTrimmed: trimmed,
      ),
    );
  }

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

  int _estimateProtected(
    List<MapEntry<int, InferencePromptSection>> entries,
    Map<int, String> contentByIndex,
  ) {
    var total = 0;
    for (final entry in entries) {
      total += _estimateSection(
        entry.value,
        contentByIndex[entry.key] ?? entry.value.content,
      );
    }
    return total;
  }

  /// Returns null when [section] cannot be shortened to [available] tokens.
  String? _fit(InferencePromptSection section, int available) {
    final fit = section.fitContent;
    if (fit == null) return null;
    if (_estimateSection(section, section.content) <= available) {
      return section.content;
    }
    // The estimate counts two characters per token, or fewer when they take
    // more bytes, so try again with less until it fits.
    for (var chars = available * 2; chars > 0; chars = chars * 3 ~/ 4) {
      final shortened = fit(chars);
      if (_estimateSection(section, shortened) <= available) return shortened;
    }
    return null;
  }

  int _compactCost(
    Iterable<MapEntry<int, InferencePromptSection>> entries,
    InferencePromptSectionKind kind,
  ) {
    var total = 0;
    for (final entry in entries) {
      final section = entry.value;
      if (section.kind != kind) continue;
      total += _estimateSection(
        section,
        section.compactContent ?? section.content,
      );
    }
    return total;
  }

  int _compactionSavings(InferencePromptSection section) {
    final compact = section.compactContent;
    if (compact == null) return 0;
    return _estimateSection(section, section.content) -
        _estimateSection(section, compact);
  }

  int _estimateSection(InferencePromptSection section, String content) {
    var total = estimator.estimate(content) + 4;
    final title = section.title;
    if (title != null && title.isNotEmpty) {
      total += estimator.estimate(title) + 1;
    }
    return total;
  }

  String _render(List<InferencePromptSection> sections) {
    final buffer = StringBuffer();
    for (final section in sections) {
      if (buffer.isNotEmpty) buffer.write('\n\n');
      final title = section.title;
      if (title != null && title.isNotEmpty) {
        buffer
          ..write(title)
          ..write(':\n');
      }
      buffer.write(section.content);
    }
    return buffer.toString();
  }
}
