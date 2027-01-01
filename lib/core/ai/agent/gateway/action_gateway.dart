import '../../runtime/interfaces/inference_turn.dart';
import '../tools/agent_tool.dart';
import '../tools/scheduling/scheduling_tool_support.dart';
import '../tools/tool_arguments.dart';
import 'action_directory.dart';
import 'action_values.dart';

/// What the application should do with one model call.
sealed class GatewayDecision {
  const GatewayDecision();
}

/// Nothing to run: send [response] back to the model.
///
/// Covers both an opened domain and a call that has to be corrected.
class GatewayReply extends GatewayDecision {
  const GatewayReply(this.response);

  final Map<String, Object?> response;
}

/// A well-formed call to [toolName]. It is not authorized: permission,
/// approval, and audit still apply before it runs.
class ActionRequested extends GatewayDecision {
  const ActionRequested(
    this.toolName,
    this.arguments, {
    this.targetWords,
    this.categoryName,
  });

  /// The category the model named. The application must look up its id.
  final String? categoryName;

  /// What the user called the item. When set, the application must find its id
  /// and put it in [arguments] before anything runs.
  final String? targetWords;

  final String toolName;
  final Map<String, Object?> arguments;
}

/// Tracks which functions the model has during one request.
///
/// It starts with the common lookups. Opening a domain for one action replaces
/// them with that action's tools, so the request stays small. The gateway never
/// runs a tool.
class ActionGateway {
  ActionGateway(this.directory, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  /// Enough for a request that spans several domains, with a bound on loops.
  static const maxInspections = 4;

  /// Extra argument of every function: the model's own name for the step. As a
  /// required argument it is filled in reliably. It never reaches a tool.
  static const activity = 'step';

  /// How the model should speak before it acts.
  static const activityInstruction =
      'Before you call a function, first write one short sentence to the user, '
      'in your own words and their language, about what you are going to do. '
      'In $activity, describe it to the user in 2 to 6 everyday words, never '
      'with a function name.';

  /// Experiment before E-1: used instead once a domain is open. Asked for a
  /// sentence first, the model often wrote only that sentence and stopped.
  static const actFirstInstruction =
      'Call the function you need right away, without writing anything first. '
      'If something it needs is missing or unclear, ask the user instead; '
      'never make it up. After the result, tell the user what happened in '
      'their language. In $activity, describe the call to the user in 2 to 6 '
      'everyday words, never with a function name.';

  /// Replaces `id` for tools that can find the item from the user's words.
  static const _item = 'item';

  /// Replaces `category_id` for tools that can find a category by name.
  static const _category = 'category';
  static const _categoryId = 'category_id';

  static const _maxDescriptionChars = 90;

  final ActionDirectory directory;
  final DateTime Function() _clock;

  ({ActionDomain domain, DomainAction action})? _open;
  int _inspections = 0;

  static const _rangeLookups = {'list_transactions', 'list_upcoming'};

  /// The time every step of this request uses.
  DateTime get now => _clock();

  /// Null until the model opens a domain.
  ActionDomain? get openDomain => _open?.domain;

  /// What the model opened its domain for, or null.
  DomainAction? get openAction => _open?.action;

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
              _rangeLookups.contains(tool.name) &&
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

  GatewayDecision handle(InferenceToolCall call) =>
      call.name == ActionDirectory.inspectDomain
      ? _inspect(call.arguments['domain'], call.arguments['action'])
      : _request(
          InferenceToolCall(
            name: call.name,
            arguments: {...call.arguments}..remove(activity),
          ),
        );

  GatewayDecision _inspect(Object? name, Object? actionName) {
    final domain = directory.find(name);
    if (domain == null) {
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
    final requested = (domain: domain, action: action);
    if (requested != _open) {
      if (_inspections >= maxInspections) {
        return _reject(
          'No more domains can be opened for this request. Answer with what '
          'you have and say what is missing.',
        );
      }
      _inspections++;
      _open = requested;
    }
    final needsDates = _tools.any(
      (tool) => ActionValues.usesDates(tool.parameterSchema),
    );
    return GatewayReply({
      'status': 'opened',
      'next': _nextHint(domain, action),
      if (needsDates) 'dates': ActionValues.describeDates(_clock()),
      if (domain.limitations.isNotEmpty) 'limits': domain.limitations,
    });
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

  GatewayDecision _request(InferenceToolCall call) {
    final owner = directory.ownerOf(call.name);
    if (owner == null) {
      return _reject('Unknown function. Call inspectDomain first.');
    }
    final tool = owner.tools.firstWhere((tool) => tool.name == call.name);
    if (!_tools.contains(tool)) {
      return _reject(
        '${call.name} is not open. Call inspectDomain with domain '
        '${owner.name} and action ${DomainAction.of(tool).name} first.',
      );
    }
    final schema = tool.parameterSchema;
    var given = _withTwoDigitHours(call.arguments);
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
        return _reject('item is required: its name or id', tool: tool);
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
      return _reject(problems.join('; '), tool: tool);
    }
    return ActionRequested(
      call.name,
      translated.arguments,
      targetWords: targetWords,
      categoryName: categoryName == '' ? null : categoryName,
    );
  }

  /// These keep the day of the item when they are given only a time.
  static const _keepsDay = {'update_event', 'update_reminder'};

  /// Refuses times that would be saved as another moment than the model meant.
  List<String> _timeProblems(AgentTool tool, Map<String, Object?> given) {
    final example = '${now.toIso8601String().substring(0, 10)}T16:00';
    return [
      for (final MapEntry(:key, :value) in given.entries)
        if (value is String && key.endsWith('_at'))
          if (_zone.hasMatch(value.trim()))
            '$key must be local time without a time zone, e.g. $example'
          else if (SchedulingToolSupport.isTimeOnly(value) &&
              !_keepsDay.contains(tool.name))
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

  /// Says plainly that nothing ran, so the model cannot report success.
  GatewayReply _reject(String error, {AgentTool? tool}) => GatewayReply({
    'status': 'not_executed',
    'error': error,
    if (tool != null) 'parameters': _schemaFor(tool),
  });

  static String _firstSentence(String description) {
    final end = description.indexOf('. ');
    final sentence = end < 0 ? description : description.substring(0, end + 1);
    return sentence.length <= _maxDescriptionChars
        ? sentence
        : '${sentence.substring(0, _maxDescriptionChars - 1)}…';
  }
}
