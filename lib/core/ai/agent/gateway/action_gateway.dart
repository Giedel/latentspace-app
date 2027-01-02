import 'dart:convert';

import '../../runtime/interfaces/inference_turn.dart';
import '../agent_response.dart';
import '../agent_status.dart';
import '../task_evidence.dart';
import '../tools/agent_tool.dart';
import '../tools/scheduling/scheduling_tool_support.dart';
import '../tools/tool_arguments.dart';
import '../tools/tool_outcome.dart';
import 'action_directory.dart';
import 'action_values.dart';

/// What the application should do with one model call.
sealed class GatewayDecision {
  const GatewayDecision();
}

/// Nothing to run: send [response] back to the model.
///
/// Covers an opened domain, a call that has to be corrected, and a call that
/// must not run again.
class GatewayReply extends GatewayDecision {
  const GatewayReply(
    this.response, {
    this.outcome,
    this.opened,
    this.rejected = const {},
    this.offered = const {},
    this.restoresText = false,
  });

  final Map<String, Object?> response;

  /// Why the call did not run, or null when it was about opening an area.
  final ExecutionOutcome? outcome;

  /// The area that was opened, and what for.
  final ({String area, DomainAction action})? opened;

  /// The arguments that were wrong.
  final Set<String> rejected;

  /// The ids of the items the model can choose from.
  final Set<String> offered;

  /// Whether [response] is a stored result whose text the model had lost, and
  /// this is the first time it gets it back since an action ran.
  final bool restoresText;
}

/// A well-formed call to [toolName]. It is not authorized: permission,
/// approval, and audit still apply before it runs.
class ActionRequested extends GatewayDecision {
  const ActionRequested(
    this.toolName,
    this.arguments, {
    this.targetWords,
    this.categoryName,
    this.isIncomplete = false,
    this.asked,
    this.checksFirst = false,
  });

  /// What the model wrote, without its name for the step, if that is known.
  final Map<String, Object?>? asked;

  /// Whether the stored data must be checked before it runs again.
  final bool checksFirst;

  /// Whether the category the model named does not exist and was left out.
  final bool isIncomplete;

  /// The category the model named. The application must look up its id.
  final String? categoryName;

  /// What the user called the item. When set, the application must find its id
  /// and put it in [arguments] before anything runs.
  final String? targetWords;

  final String toolName;
  final Map<String, Object?> arguments;
}

/// Decides for each call of one request whether it may run, or answers it with
/// the reason why not. A call is never changed into another one.
///
/// It starts with the common lookups. Opening a domain for one action replaces
/// them with that action's tools, so the request stays small. The gateway never
/// runs a tool: the agent runner owns permission, execution, and audit, and
/// reports each outcome back through [record].
class ActionGateway {
  ActionGateway(this.directory, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  /// Extra argument of every function: the model's own name for the step. As a
  /// required argument it is filled in reliably. It never reaches a tool.
  static const activity = 'step';

  /// How the model should speak before it acts.
  static const activityInstruction =
      'Before you call a function, first write one short sentence to the user, '
      'in your own words and their language, about what you are going to do. '
      'In $activity, describe it to the user in 2 to 6 everyday words, never '
      'with a function name.';

  /// Replaces `id` for tools that can find the item from the user's words.
  static const _item = 'item';

  /// Replaces `category_id` for tools that can find a category by name.
  static const _category = 'category';
  static const _categoryId = 'category_id';

  static const _maxDescriptionChars = 90;
  static const _maxChoices = 5;
  static const _maxActivityChars = 80;

  /// Failed attempts in a row after which a function is not run again.
  static const _maxFailures = 3;

  final ActionDirectory directory;
  final DateTime Function() _clock;

  ({ActionDomain domain, DomainAction action})? _open;

  /// Whether a domain was opened in this turn and not used since.
  bool _hasUnusedDomain = false;

  /// The answers to successful calls that would give nothing new if repeated.
  final Map<String, Map<String, Object?>> _succeeded = {};

  /// Those that a change makes outdated.
  final Set<String> _lookups = {};

  /// Lookups given back from storage since the last action ran.
  final Set<String> _restored = {};

  /// What the user did not allow. It is not asked again in this request.
  final Set<String> _deniedCalls = {};
  bool _isOnlineDenied = false;

  /// Every call so far, except opening an area.
  final List<CallEvidence> _calls = [];

  /// Whether a call of this turn failed or was refused.
  bool _hasFailure = false;

  /// Ids the model was shown, so it may use one instead of a name.
  final Set<String> _shownIds = {};

  /// Something the model should know about the call that is running.
  String? _remark;

  /// The time every step of this request uses.
  DateTime get now => _clock();

  /// Null until the model opens a domain.
  ActionDomain? get openDomain => _open?.domain;

  /// Whether the tool named [name] changes data. Unknown tools are treated as
  /// changes so their results are not shortened away.
  bool isChange(String name) =>
      name != ActionDirectory.inspectDomain &&
      (directory.toolNamed(name)?.behavior.operation.isChange ?? true);

  /// Opened functions that find their item from the user's words.
  List<String> get targetTools => [
    for (final tool in _open == null ? const <AgentTool>[] : _tools)
      if (tool is FindsTarget) tool.name,
  ];

  static bool _needsItem(DomainAction action) =>
      action == DomainAction.change || action == DomainAction.delete;

  List<AgentTool> get _tools {
    final open = _open;
    return open == null
        ? directory.directLookups
        : open.domain.toolsFor(open.action);
  }

  /// Functions to declare in the next model step.
  List<InferenceToolDeclaration> get declarations => [
    InferenceToolDeclaration(
      name: directory.inspectDeclaration.name,
      description: directory.inspectDeclaration.description,
      parameters: _withActivity(directory.inspectDeclaration.parameters),
    ),
    for (final tool in _tools)
      InferenceToolDeclaration(
        name: tool.name,
        description: _descriptionFor(tool),
        parameters: _withActivity(_schemaFor(tool)),
      ),
  ];

  /// Offers a date range only after opening a domain to read. Elsewhere the
  /// model filled in "this week" unasked, or the wrong day, and missed the
  /// item. The results name their days anyway.
  Map<String, Object?> _schemaFor(AgentTool tool) {
    var schema = ActionValues.schemaForModel(tool.parameterSchema);
    if (tool is FindsCategory) schema = _withCategory(schema);
    if (tool is FindsTarget) return _withItem(schema);
    if (_open?.action == DomainAction.read) return schema;
    return {
      ...schema,
      'properties': {...schema['properties']! as Map}
        ..removeWhere(
          (key, _) =>
              tool.behavior.operation == ToolOperation.find &&
                  (key == 'from' || key == 'to') ||
              // Asked about yesterday, the model looked at one entry only.
              _open == null && key == 'limit',
        ),
    };
  }

  /// Worded for the model, which repeats these words to the user.
  static String _descriptionFor(AgentTool tool) {
    final text = _firstSentence(tool.description)
        .replaceFirst('Soft-delete', 'Delete');
    return tool is FindsTarget ? text.replaceFirst(' by id', '') : text;
  }

  static Map<String, Object?> _withCategory(Map<String, Object?> schema) => {
    ...schema,
    'properties': {
      for (final MapEntry(:key, :value)
          in (schema['properties']! as Map).entries)
        if (key == _categoryId)
          _category: {'type': 'string', 'description': 'e.g. Transport'}
        else
          key: value,
    },
  };

  static Map<String, Object?> _withItem(Map<String, Object?> schema) => {
    ...schema,
    'properties': {
      _item: {
        'type': 'string',
        'description': 'Its name, or its id from a result',
      },
      for (final MapEntry(:key, :value)
          in (schema['properties']! as Map).entries)
        if (key == 'title')
          key: {...value as Map, 'description': 'Only to rename it'}
        else if (key != 'id')
          key: value,
    },
    'required': [
      _item,
      for (final key in schema['required']! as List)
        if (key != 'id') key,
    ],
  };

  static Map<String, Object?> _withActivity(Map<String, Object?> schema) => {
    ...schema,
    'properties': {
      // Explained once in the instruction, because every word here is repeated
      // for each function.
      activity: {'type': 'string'},
      ...schema['properties']! as Map,
    },
    'required': [activity, ...?schema['required'] as List?],
  };

  /// The model's name for a step, or null when it gave none that can be shown.
  static String? activityOf(InferenceToolCall call) {
    final value = call.arguments[activity];
    if (value is! String) return null;
    final text = value.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isEmpty) return null;
    return text.length <= _maxActivityChars
        ? text
        : '${text.substring(0, _maxActivityChars - 1).trimRight()}…';
  }

  /// Must be called before the calls of a new model turn.
  void startTurn() {
    _hasUnusedDomain = false;
    _hasFailure = false;
  }

  /// Says whether [call] may run now, with its names looked up.
  ///
  /// [isShortened] tells whether the model can no longer read all of an answer
  /// it got before. Such a lookup is answered again from the stored result.
  Future<GatewayDecision> decide(
    InferenceToolCall call, {
    required bool Function(Map<String, Object?> response) isShortened,
  }) async {
    if (call.name != ActionDirectory.inspectDomain) {
      final asked = {...call.arguments}..remove(activity);
      final decision = await _decide(call.name, asked, isShortened);
      if (decision is GatewayReply) {
        _remember(
          CallEvidence(
            tool: call.name,
            behavior: directory.toolNamed(call.name)?.behavior,
            arguments: asked,
            outcome: decision.outcome,
            rejected: decision.rejected,
            offered: decision.offered,
          ),
        );
      }
      return decision;
    }
    if (_hasUnusedDomain) {
      // Opening it now would close the first one before it was used.
      return GatewayReply({
        'status': 'not_opened_yet',
        'error':
            'Only one domain is open at a time, and '
            '${openDomain?.name} is open now.',
      });
    }
    final reply = _inspect(call.arguments['domain'], call.arguments['action']);
    if (reply.opened != null) _hasUnusedDomain = true;
    return reply;
  }

  Future<GatewayDecision> _decide(
    String name,
    Map<String, Object?> asked,
    bool Function(Map<String, Object?> response) isShortened,
  ) async {
    final tool = directory.toolNamed(name);
    if (tool != null) {
      if (_whyNotNow(tool) case final reason?) return _notRun(reason);
    }
    final decision = _request(name, asked);
    return decision is ActionRequested
        ? await _prepare(decision, isShortened)
        : decision;
  }

  /// Why [tool] may not run now, whatever it is called with.
  String? _whyNotNow(AgentTool tool) {
    final earlier = _calls.where((call) => call.tool == tool.name);
    // The model could add the same item under other words.
    if (tool.behavior.repeat == RepeatEffect.adds &&
        earlier.any((call) => call.isUnknown)) {
      return 'An earlier ${tool.name} may have been saved, so it was not run '
          'again. Tell the user to check.';
    }
    final failures = earlier
        .toList()
        .reversed
        .where((call) => call.outcome != ExecutionOutcome.notRun)
        .takeWhile((call) => _isFailedAttempt(call.outcome));
    if (failures.length >= _maxFailures) {
      return '${tool.name} failed $_maxFailures times in a row, so it was not '
          'run again. Tell the user.';
    }
    if (_hasFailure && tool.behavior.operation.isChange) {
      return 'Not run, because another step of this turn did not work. Call it '
          'again if it does not depend on that step.';
    }
    return null;
  }

  static bool _isFailedAttempt(ExecutionOutcome? outcome) => switch (outcome) {
    ExecutionOutcome.invalidArguments ||
    ExecutionOutcome.unclearTarget ||
    ExecutionOutcome.executionFailed ||
    ExecutionOutcome.temporaryFailure ||
    ExecutionOutcome.outcomeUnknown => true,
    _ => false,
  };

  GatewayReply _notRun(String reason) => GatewayReply({
    'status': 'not_executed',
    'error': reason,
  }, outcome: ExecutionOutcome.notRun);

  void _remember(CallEvidence call) {
    _calls.add(call);
    if (call.isFailure) _hasFailure = true;
  }

  /// Looks up the names in a call, or says why it cannot run.
  Future<GatewayDecision> _prepare(
    ActionRequested requested,
    bool Function(Map<String, Object?> response) isShortened,
  ) async {
    final tool = directory.toolNamed(requested.toolName)!;
    var arguments = requested.arguments;
    _remark = null;
    if (requested.categoryName case final name?) {
      final id = await (tool as FindsCategory).findCategoryId(
        name,
        kind: arguments['kind'] as String?,
      );
      if (id == null) {
        // Creating it may be what just failed.
        if (TaskEvidence(calls: _calls).unsettled.isNotEmpty) {
          return GatewayReply(
            {
              'status': 'not_executed',
              'error':
                  'There is no category "$name". Use another one or leave it '
                  'out.',
            },
            outcome: ExecutionOutcome.invalidArguments,
            rejected: const {_category, _categoryId},
          );
        }
        _remark = 'There is no category "$name", so none was set.';
      } else {
        arguments = {...arguments, 'category_id': id};
      }
    }
    if (requested.targetWords case final words?) {
      final found = _shownIds.contains(words)
          ? (items: [(id: words, label: words)], isCertain: true)
          : await (tool as FindsTarget).findTargets(words);
      if (!found.isCertain || found.items.length != 1) {
        return GatewayReply(
          _unclearItem(words, found),
          outcome: ExecutionOutcome.unclearTarget,
          offered: {for (final item in found.items.take(_maxChoices)) item.id},
        );
      }
      arguments = {...arguments, 'id': found.items.single.id};
    }
    final key = _key(requested.toolName, arguments);
    if (_deniedCalls.contains(key) ||
        _isOnlineDenied && tool.risk == ToolRisk.external) {
      return const GatewayReply(
        _denied,
        outcome: ExecutionOutcome.permissionDenied,
      );
    }
    if (_succeeded[key] case final earlier?) {
      return _repeated(key, tool, earlier, isShortened: isShortened(earlier));
    }
    final attempts = [
      for (final call in _calls)
        if (_isFailedAttempt(call.outcome) &&
            call.tool == tool.name &&
            _key(call.tool, call.arguments) == key)
          call.outcome,
    ];
    if (attempts.isNotEmpty) {
      final mayRepeat = switch (attempts.last) {
        ExecutionOutcome.temporaryFailure ||
        ExecutionOutcome.outcomeUnknown => attempts.length == 1,
        _ => false,
      };
      if (!mayRepeat) {
        return _notRun(
          'This exact call already failed, so it was not run again. Change it, '
          'or tell the user.',
        );
      }
    }
    return ActionRequested(
      requested.toolName,
      arguments,
      isIncomplete: _remark != null,
      asked: requested.asked,
      checksFirst: attempts.lastOrNull == ExecutionOutcome.outcomeUnknown,
    );
  }

  GatewayReply _repeated(
    String key,
    AgentTool tool,
    Map<String, Object?> earlier, {
    required bool isShortened,
  }) {
    if (isShortened && tool.behavior.operation.isLookup) {
      // A copy, because the conversation tracks each answer on its own.
      final again = _succeeded[key] = {...earlier};
      return GatewayReply(
        again,
        outcome: ExecutionOutcome.alreadyDone,
        restoresText: _restored.add(key),
      );
    }
    return GatewayReply({
      'status': 'already_done',
      'error':
          'This exact call already succeeded.'
          '${isShortened ? '' : ' Its result is above.'}',
    }, outcome: ExecutionOutcome.alreadyDone);
  }

  /// Shows the model what [words] could mean, so that it can pick or ask.
  Map<String, Object?> _unclearItem(String words, TargetMatches found) {
    final shown = found.items.take(_maxChoices);
    _shownIds.addAll(shown.map((item) => item.id));
    final more = found.items.length - shown.length;
    return {
      'status': 'not_executed',
      'error': switch (found) {
        (items: [], isCertain: _) => 'No item is called "$words".',
        (items: _, isCertain: true) => 'Several items fit "$words".',
        _ => 'No item is called exactly "$words". These are similar.',
      },
      if (shown.isNotEmpty)
        'items': [
          for (final item in shown) {'id': item.id, 'name': item.label},
        ],
      if (more > 0) 'more': more,
    };
  }

  static const _denied = <String, Object?>{
    'status': 'denied',
    'error': 'The user did not allow this, so it was not done.',
  };

  /// Remembers how a call ended and returns what the model is told about it.
  Map<String, Object?> record(AgentStepObservation outcome) {
    final tool = directory.toolNamed(outcome.toolName);
    final risk = tool?.risk;
    final key = _key(outcome.toolName, outcome.arguments);
    _hasUnusedDomain = false;
    _remember(
      CallEvidence(
        tool: outcome.toolName,
        behavior: tool?.behavior,
        arguments: outcome.arguments,
        asked: outcome.asked,
        outcome: outcome.outcome,
        confirmation: outcome.confirmation,
        rejected: outcome.rejected,
      ),
    );
    if (outcome.isDenied) {
      _deniedCalls.add(key);
      if (risk == ToolRisk.external) _isOnlineDenied = true;
      return _denied;
    }
    _restored.clear();
    final result = ActionValues.resultForModel(outcome.output, now: now);
    // Of no more use, and the model read it out to the user.
    if (tool is FindsTarget || risk == ToolRisk.destructive) {
      result.remove('id');
    }
    _collectIds(result);
    final answer = {
      'status': switch (outcome.outcome) {
        ExecutionOutcome.succeeded => 'done',
        ExecutionOutcome.outcomeUnknown => 'unknown',
        _ => 'failed',
      },
      ...result,
      if (!outcome.isError) 'remark': ?_remark,
    };
    // A change makes earlier lookups outdated, so those may run again. Also
    // after an error, because something may have been saved before it.
    final isChange = tool?.behavior.operation.isChange ?? true;
    if (isChange) _lookups.forEach(_succeeded.remove);
    if (!outcome.isError) {
      _succeeded[key] = answer;
      if (!isChange) _lookups.add(key);
    }
    return answer;
  }

  void _collectIds(Object? value) {
    if (value is List) value.forEach(_collectIds);
    if (value is! Map) return;
    if (value['id'] case final String id) _shownIds.add(id);
    value.values.forEach(_collectIds);
  }

  static String _key(String tool, Map<String, Object?> arguments) => jsonEncode(
    [
      tool,
      for (final key in arguments.keys.toList()..sort()) [key, arguments[key]],
    ],
  );

  GatewayReply _inspect(Object? name, Object? actionName) {
    final domain = directory.find(name);
    if (domain == null) {
      if (directory.whyUnavailable(name) case final reason?) {
        return _unavailable(reason);
      }
      return _reject(
        'Unknown domain. Use one of: '
        '${directory.domains.map((domain) => domain.name).join(', ')}.',
      );
    }
    // With one possible action, a wrong guess is no reason to refuse.
    final action = domain.actions.length == 1
        ? domain.actions.single
        : DomainAction.values.asNameMap()[actionName];
    if (action == null || !domain.actions.contains(action)) {
      return _reject(
        'Unknown action for ${domain.name}. Use one of: '
        '${domain.actions.map((action) => action.name).join(', ')}.',
      );
    }
    _open = (domain: domain, action: action);
    final needsDates = _tools.any(
      (tool) => ActionValues.usesDates(tool.parameterSchema),
    );
    return GatewayReply(
      {
        'status': 'opened',
        'next': _nextHint(domain, action),
        if (needsDates) 'dates': ActionValues.describeDates(_clock()),
        if (domain.limitations.isNotEmpty) 'limits': domain.limitations,
      },
      opened: (area: domain.name, action: action),
    );
  }

  String _nextHint(ActionDomain domain, DomainAction action) {
    final opened = 'The ${domain.name} functions are available now.';
    if (action == DomainAction.add) {
      return '$opened Call the one you need. If the user left out something '
          'it needs, such as a time, ask for it; never make it up.';
    }
    if (!_needsItem(action)) return '$opened Call the one you need.';
    final byWords = targetTools;
    return [
      opened,
      if (byWords.isNotEmpty)
        '${byWords.join(' and ')} can find the item by its name.',
      '${byWords.isEmpty ? 'Find' : 'For anything else find'} the item with a '
          'list or search function first.',
    ].join(' ');
  }

  GatewayDecision _request(String name, Map<String, Object?> asked) {
    final owner = directory.ownerOf(name);
    if (owner == null) {
      if (directory.whyToolUnavailable(name) case final reason?) {
        return _unavailable(reason, outcome: ExecutionOutcome.unavailable);
      }
      return _reject(
        'Unknown function. Call inspectDomain first.',
        outcome: ExecutionOutcome.unavailable,
      );
    }
    final tool = owner.tools.firstWhere((tool) => tool.name == name);
    if (!_tools.contains(tool)) {
      return _reject(
        '$name is not open. Call inspectDomain with domain '
        '${owner.name} and action ${DomainAction.of(tool).name} first.',
        outcome: ExecutionOutcome.unavailable,
      );
    }
    final schema = tool.parameterSchema;
    var given = _withTwoDigitHours(asked);
    // The model fills in "" for what it has no value for.
    final required = schema['required'];
    given.removeWhere(
      (key, value) =>
          value is String &&
          value.trim().isEmpty &&
          !(required is List && required.contains(key)),
    );
    String? targetWords;
    if (tool is FindsTarget) {
      targetWords = '${given[_item] ?? given['id'] ?? ''}'.trim();
      if (targetWords.isEmpty) {
        return _reject(
          'item is required: its name or id',
          tool: tool,
          outcome: ExecutionOutcome.invalidArguments,
          rejected: const {_item, 'id'},
        );
      }
      given = {...given, 'id': 'to be found'}..remove(_item);
    }
    String? categoryName;
    if (tool is FindsCategory) {
      categoryName = '${given[_category] ?? given[_categoryId] ?? ''}'.trim();
      given = {...given}
        ..remove(_category)
        ..remove(_categoryId);
    }
    final translated = ActionValues.argumentsForTool(given, schema);
    final problems = [
      ..._timeProblems(tool, given),
      if (translated.problem case final problem?)
        problem
      else
        for (final error in ToolArgumentValidator.validate(
          translated.arguments,
          schema,
        ))
          ActionValues.problemForModel(error),
    ];
    if (problems.isNotEmpty) {
      return _reject(
        problems.join('; '),
        tool: tool,
        outcome: ExecutionOutcome.invalidArguments,
        rejected: rejectedArguments(problems.join('; '), {
          ...asked.keys,
          ...(_schemaFor(tool)['properties']! as Map).keys.cast<String>(),
        }),
      );
    }
    return ActionRequested(
      name,
      translated.arguments,
      asked: asked,
      targetWords: targetWords,
      categoryName: categoryName == '' ? null : categoryName,
    );
  }

  /// Refuses times that would be saved as another moment than the model meant.
  List<String> _timeProblems(AgentTool tool, Map<String, Object?> given) {
    final example = '${now.toIso8601String().substring(0, 10)}T16:00';
    return [
      for (final MapEntry(:key, :value) in given.entries)
        if (value is String && key.endsWith('_at'))
          if (_zone.hasMatch(value.trim()))
            '$key must be local time without a time zone, e.g. $example'
          else if (SchedulingToolSupport.isTimeOnly(value) && tool is! KeepsDay)
            '$key needs the date too, e.g. $example',
    ];
  }

  static final _zone = RegExp(
    r'\d(?:Z|[+-]\d{2}:?\d{2})$',
    caseSensitive: false,
  );

  /// Reads "7:00" as "07:00". Only the spelling differs.
  static Map<String, Object?> _withTwoDigitHours(
    Map<String, Object?> arguments,
  ) => {
    for (final MapEntry(:key, :value) in arguments.entries)
      key: value is String && key.endsWith('_at')
          ? value.trim().replaceFirstMapped(
              RegExp(r'(^|[T ])(\d:)'),
              (match) => '${match[1]}0${match[2]}',
            )
          : value,
  };

  GatewayReply _unavailable(String reason, {ExecutionOutcome? outcome}) =>
      GatewayReply({
        'status': 'unavailable',
        'error': reason,
      }, outcome: outcome);

  /// Says plainly that nothing ran, so the model cannot report success.
  GatewayReply _reject(
    String error, {
    AgentTool? tool,
    ExecutionOutcome? outcome,
    Set<String> rejected = const {},
  }) => GatewayReply(
    {
      'status': 'not_executed',
      'error': error,
      if (tool != null) 'parameters': _schemaFor(tool),
    },
    outcome: outcome,
    rejected: rejected,
  );

  static String _firstSentence(String description) {
    final end = description.indexOf('. ');
    final sentence = end < 0 ? description : description.substring(0, end + 1);
    return sentence.length <= _maxDescriptionChars
        ? sentence
        : '${sentence.substring(0, _maxDescriptionChars - 1)}…';
  }
}
