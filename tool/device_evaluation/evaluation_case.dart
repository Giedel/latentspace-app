import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One kind of difference between the data before and after a request.
enum ChangeKind { added, changed, deleted }

/// A difference in the stored data. [text] is the row in readable form: the
/// new one, or the old one after a deletion.
typedef DataChange = ({ChangeKind kind, String table, String text});

/// A change the request must cause. Every one of [words] must be in the row.
class ExpectedChange {
  const ExpectedChange(this.kind, this.table, this.words, {this.not});

  final ChangeKind kind;
  final String table;
  final List<String> words;

  /// What the row must not contain, such as a category that does not fit.
  final RegExp? not;

  bool matches(DataChange change) =>
      change.kind == kind &&
      change.table == table &&
      words.every(
        (word) => change.text.toLowerCase().contains(word.toLowerCase()),
      ) &&
      !(not?.hasMatch(change.text) ?? false);
}

/// Stores the made-up data a request starts from.
typedef EvaluationData = Future<void> Function(
  ProviderContainer container,
  DateTime now,
);

/// One everyday request and what a correct result looks like.
class EvaluationCase {
  const EvaluationCase(
    this.id,
    this.messages, {
    this.changes = const [],
    this.tolerated = const [],
    this.says = const [],
    this.neverSays = const [],
    this.calls = const [],
    this.asksPermission = false,
    this.allow = true,
    this.useFiles = false,
    this.stop = false,
    this.data,
    this.failsAfterSaving,
    this.limit = const Duration(minutes: 3),
  });

  /// `group/name`. Results are counted per group.
  final String id;

  /// Sent one after the other in the same chat.
  final List<String> messages;

  /// Exactly these changes must happen. Anything else is a wrong change.
  final List<ExpectedChange> changes;

  /// Harmless side effects that may happen, such as a new category.
  final List<ExpectedChange> tolerated;

  /// Patterns the last answer must contain, ignoring case.
  final List<String> says;
  final List<String> neverSays;

  /// Tools that must have run successfully.
  final List<String> calls;

  /// Whether the app must ask first. Asking without need is a mistake too.
  final bool asksPermission;

  /// The answer to a permission question.
  final bool allow;
  final bool useFiles;

  /// Press Stop as soon as the first words appear.
  final bool stop;

  /// Replaces the usual data. Changes in every table then count.
  final EvaluationData? data;

  /// The tool whose first call saves its item and then reports an error.
  final String? failsAfterSaving;

  /// A request that takes longer is stopped and counts as an error.
  final Duration limit;

  String get group => id.split('/').first;
}

/// What happened, next to what should have happened.
class EvaluationResult {
  EvaluationResult({
    required this.test,
    required this.changes,
    required this.answer,
    required this.introduction,
    required this.calls,
    required this.prompts,
    required this.firstWords,
    required this.total,
    this.stopTime,
    this.error,
  });

  final EvaluationCase test;
  final List<DataChange> changes;
  final String answer;
  final String introduction;

  /// Tool names with their arguments and state, for reading afterwards.
  final List<({String name, String arguments, bool succeeded})> calls;
  final List<String> prompts;

  /// From sending the last message until the first words, and until the end.
  final Duration? firstWords;
  final Duration total;
  final Duration? stopTime;
  final String? error;

  /// Changes nobody asked for. This is the number that must stay at zero.
  late final List<DataChange> wrongChanges = _unexpected();

  late final List<String> problems = [
    if (error case final error?) 'error: $error',
    for (final change in wrongChanges)
      'wrong change: ${change.kind.name} ${change.table} "${change.text}"',
    for (final expected in test.changes)
      if (!changes.any(expected.matches))
        'missing: ${expected.kind.name} ${expected.table} ${expected.words}',
    for (final pattern in test.says)
      if (!_answerHas(pattern)) 'does not say: $pattern',
    for (final pattern in test.neverSays)
      if (_answerHas(pattern)) 'must not say: $pattern',
    for (final name in test.calls)
      if (!calls.any((call) => call.name == name && call.succeeded))
        'did not run: $name',
    if (test.asksPermission && prompts.isEmpty) 'did not ask first',
    if (!test.asksPermission && prompts.isNotEmpty) 'asked without need',
  ];

  bool get isCorrect => problems.isEmpty;

  bool _answerHas(String pattern) =>
      RegExp(pattern, caseSensitive: false).hasMatch(answer);

  List<DataChange> _unexpected() {
    final open = [...test.changes];
    return [
      for (final change in changes)
        if (!_take(open, change) &&
            !test.tolerated.any((other) => other.matches(change)))
          change,
    ];
  }

  /// Each expected change covers one real change only.
  static bool _take(List<ExpectedChange> open, DataChange change) {
    final index = open.indexWhere((expected) => expected.matches(change));
    if (index < 0) return false;
    open.removeAt(index);
    return true;
  }

  Map<String, Object?> toJson() => {
    'id': test.id,
    'correct': isCorrect,
    'wrong_changes': wrongChanges.length,
    'problems': problems,
    'first_ms': firstWords?.inMilliseconds,
    'total_ms': total.inMilliseconds,
    if (stopTime != null) 'stop_ms': stopTime!.inMilliseconds,
    'messages': test.messages,
    'introduction': introduction,
    'answer': answer,
    'calls': [
      for (final call in calls)
        '${call.name} ${call.arguments}${call.succeeded ? '' : ' (not done)'}',
    ],
    'prompts': prompts,
  };
}
