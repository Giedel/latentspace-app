import 'dart:convert';

import '../../database/app_database.dart';
import 'agent_status.dart';
import 'gateway/action_directory.dart';
import 'tools/agent_tool.dart';
import 'tools/tool_outcome.dart';

/// A kind of change the model said it was going to make: to add, change or
/// delete something in one area. It is never evidence that it did.
typedef ChangeIntent = ({String area, DomainAction action});

/// What one call of the model proves.
class CallEvidence {
  CallEvidence({
    required this.tool,
    required this.behavior,
    required this.arguments,
    Map<String, Object?>? asked,
    required this.outcome,
    this.confirmation,
    this.rejected = const {},
    this.offered = const {},
  }) : asked = asked ?? arguments;

  /// Reads a stored call. [behavior] is null for a tool the app does not know.
  factory CallEvidence.fromStored(AgentToolCall row, ToolBehavior? behavior) {
    final execution = executionIn(row.resultJson);
    final outcome = outcomeOf(row.resultJson);
    Set<String> texts(String key) => {
      if (execution[key] case final List<Object?> values)
        ...values.whereType<String>(),
    };
    return CallEvidence(
      tool: row.toolName,
      behavior: behavior,
      arguments: _map(row.argumentsJson),
      asked: switch (execution[SettledCall.askedKey]) {
        final Map<String, Object?> asked => asked,
        _ => null,
      },
      outcome: outcome?.outcome,
      confirmation: outcome?.confirmation,
      rejected: texts(SettledCall.rejectedKey),
      offered: texts(SettledCall.offeredKey),
    );
  }

  final String tool;
  final ToolBehavior? behavior;

  /// What the tool got, or for a refused call what the model wrote.
  final Map<String, Object?> arguments;

  /// What the model wrote, with its own names.
  final Map<String, Object?> asked;

  /// Null for a call that started and never finished.
  final ExecutionOutcome? outcome;
  final Confirmation? confirmation;

  /// The arguments that were wrong.
  final Set<String> rejected;

  /// The ids of the items the model could choose from.
  final Set<String> offered;

  bool get isChange => behavior?.operation.isChange ?? false;
  bool get isLookup => behavior?.operation.isLookup ?? false;

  /// Whether it ended without doing what it was called for. Repeating something
  /// that is done already is not a failure.
  bool get isFailure =>
      outcome != ExecutionOutcome.succeeded &&
      outcome != ExecutionOutcome.alreadyDone;

  /// Whether nobody knows if it changed something.
  bool get isUnknown =>
      isChange &&
      (outcome == null || outcome == ExecutionOutcome.outcomeUnknown);

  /// A change is done once the stored data confirms it. A lookup is done when it
  /// returned its data, and an empty list is data.
  bool get isDone =>
      outcome == ExecutionOutcome.succeeded &&
      (!isChange || confirmation == Confirmation.confirmed);

  ChangeIntent? get intent => switch (behavior) {
    final behavior? when isChange => (
      area: behavior.area.name,
      action: DomainAction.forOperation(behavior.operation),
    ),
    _ => null,
  };

  /// Whether [later] made up for this failed call. It must be the same call
  /// with only that corrected which was wrong with this one.
  bool isSettledBy(CallEvidence later) {
    if (later.tool != tool ||
        !later.isDone ||
        outcome == ExecutionOutcome.permissionDenied) {
      return false;
    }
    if (_isSame(asked, later.asked) || _isSame(arguments, later.arguments)) {
      return true;
    }
    return switch (outcome) {
      ExecutionOutcome.invalidArguments => _isSame(
        asked,
        later.asked,
        except: rejected,
      ),
      ExecutionOutcome.unclearTarget =>
        offered.contains(later.arguments['id']) &&
            _isSame(asked, later.asked, except: const {'item', 'id'}),
      // It was not open, so the model did not know its arguments yet.
      ExecutionOutcome.unavailable => _agree(asked, later.asked),
      _ => false,
    };
  }

  static bool _isSame(
    Map<String, Object?> first,
    Map<String, Object?> second, {
    Set<String> except = const {},
  }) => _comparable(first, except) == _comparable(second, except);

  static bool _agree(Map<String, Object?> first, Map<String, Object?> second) {
    final shared = first.keys.toSet().intersection(second.keys.toSet());
    final others = {...first.keys, ...second.keys}.difference(shared);
    return shared.isNotEmpty && _isSame(first, second, except: others);
  }

  /// The model fills in "" for what it has no value for, and writes 500.0 for
  /// 500.
  static String _comparable(Map<String, Object?> values, Set<String> except) =>
      jsonEncode([
        for (final key in values.keys.toList()..sort())
          if (!except.contains(key))
            if (values[key] case final value
                when value is! String || value.trim().isNotEmpty)
              [
                key,
                switch (value) {
                  final String text => text.trim(),
                  final num number => number.toDouble(),
                  _ => value,
                },
              ],
      ]);

  static Map<String, Object?> _map(String json) {
    try {
      final value = jsonDecode(json);
      return value is Map<String, Object?> ? value : const {};
    } on FormatException {
      // Damaged arguments match nothing.
      return const {};
    }
  }
}

/// What the stored records of a request prove about its goal.
///
/// It reads what the model called and what came of it, never what the assistant
/// wrote. The same records always give the same result.
class TaskEvidence {
  const TaskEvidence({this.opened = const {}, required this.calls});

  /// [behaviorOf] says what a tool does, or null for an unknown one.
  factory TaskEvidence.fromStored({
    required List<AgentEvent> events,
    required List<AgentToolCall> calls,
    required ToolBehavior? Function(String toolName) behaviorOf,
  }) => TaskEvidence(
    opened: {
      for (final event in events)
        if (event.eventType == AgentEventType.intentRecorded)
          ?_intentIn(event.metadataJson),
    },
    calls: [
      for (final call in calls)
        CallEvidence.fromStored(call, behaviorOf(call.toolName)),
    ],
  );

  /// The changes for which the model opened an area.
  final Set<ChangeIntent> opened;

  /// Every call except opening an area, in order.
  final List<CallEvidence> calls;

  /// The stored form of an area that was opened for [action].
  static String intentJson({required String area, required String action}) =>
      jsonEncode({
        AgentEventMetadata.area: area,
        AgentEventMetadata.action: action,
      });

  /// Null for opening an area to read, which changes nothing.
  static ChangeIntent? _intentIn(String? metadata) {
    final values = CallEvidence._map(metadata ?? '');
    final action = DomainAction.values
        .asNameMap()[values[AgentEventMetadata.action]];
    return switch (values[AgentEventMetadata.area]) {
      final String area when action != null && action != DomainAction.read => (
        area: area,
        action: action,
      ),
      _ => null,
    };
  }

  /// The failed calls that no later call made up for.
  Iterable<CallEvidence> get unsettled sync* {
    for (final (index, call) in calls.indexed) {
      if (call.isFailure && !calls.skip(index + 1).any(call.isSettledBy)) {
        yield call;
      }
    }
  }

  /// [isFinished] is whether the assistant finished its reply, and not a limit
  /// or an error.
  GoalOutcome goalOutcome({required bool isFinished}) {
    final changes = calls.where((call) => call.isChange);
    final intended = {...opened, ...changes.map((call) => call.intent!)};
    final open = unsettled.toList();
    final done = calls.where((call) => call.isDone);
    if (intended.isEmpty) {
      if (done.isEmpty) return GoalOutcome.notAchieved;
      if (open.isNotEmpty || !isFinished) return GoalOutcome.partial;
      return done.every((call) => call.isLookup)
          ? GoalOutcome.lookedUp
          : GoalOutcome.allConfirmed;
    }
    final made = changes.where(
      (call) => call.outcome == ExecutionOutcome.succeeded,
    );
    if (open.any((call) => call.isUnknown) ||
        made.any(
          (call) =>
              (call.confirmation ?? Confirmation.unconfirmed) ==
              Confirmation.unconfirmed,
        )) {
      return GoalOutcome.unverified;
    }
    if (changes.isEmpty) return GoalOutcome.noChange;
    if (made.isEmpty) return GoalOutcome.notAchieved;
    final fulfilled = {
      for (final call in changes)
        if (call.isDone) call.intent!,
    };
    return isFinished &&
            open.isEmpty &&
            made.every((call) => call.isDone) &&
            fulfilled.containsAll(intended)
        ? GoalOutcome.allConfirmed
        : GoalOutcome.partial;
  }
}

/// The arguments that [problem] says are wrong, among [known] ones. The names
/// that tools and the model use for the same thing both count.
Set<String> rejectedArguments(String problem, Iterable<String> known) {
  const aliases = {
    'amount_minor': 'amount',
    'id': 'item',
    'category_id': 'category',
  };
  final words = {
    for (final part in problem.split(';'))
      // What follows are the allowed values, which can be names as well.
      for (final word in _word.allMatches(part.split(' must be one of').first))
        word[0]!,
  };
  return {
    for (final name in known)
      if (words.contains(name)) ...[name, ?aliases[name]],
  };
}

final _word = RegExp('[a-z]+(?:_[a-z]+)*');
