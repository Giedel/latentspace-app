import '../../runtime/interfaces/inference_turn.dart';
import '../agent_status.dart';
import '../tools/agent_tool.dart';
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
  const ActionRequested(this.toolName, this.arguments);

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

  /// Extra argument of the first call: the sentence the user reads meanwhile.
  ///
  /// Asked for as text, the model often skipped it; it does fill in a required
  /// argument. It never reaches a tool.
  static const assistantReply = 'assistant_reply';

  static const _maxDescriptionChars = 90;

  final ActionDirectory directory;
  final DateTime Function() _clock;

  ({ActionDomain domain, DomainAction action})? _open;
  int _inspections = 0;

  /// Null until the model opens a domain.
  ActionDomain? get openDomain => _open?.domain;

  /// Lookups that find the item for an opened change or deletion. Empty when
  /// the opened action needs no existing item.
  List<String> get itemLookups {
    final open = _open;
    if (open == null || !_needsItem(open.action)) return const [];
    return [
      for (final tool in _tools)
        if (tool.risk == ToolRisk.safe && tool.name.startsWith('list_'))
          tool.name,
    ];
  }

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
    if (_open == null)
      InferenceToolDeclaration(
        name: directory.inspectDeclaration.name,
        description: directory.inspectDeclaration.description,
        parameters: _withReply(directory.inspectDeclaration.parameters),
      )
    else
      directory.inspectDeclaration,
    for (final tool in _tools)
      InferenceToolDeclaration(
        name: tool.name,
        description: _firstSentence(tool.description),
        parameters: _open == null
            ? _withReply(_schemaFor(tool))
            : _schemaFor(tool),
      ),
  ];

  /// Offers a date range for expenses only after opening finances to read.
  /// Elsewhere the model filled in "this week" unasked and missed the item, or
  /// picked another one. The newest expenses carry their dates anyway.
  Map<String, Object?> _schemaFor(AgentTool tool) {
    final schema = ActionValues.schemaForModel(tool.parameterSchema);
    if (tool.name != 'list_transactions' ||
        _open?.action == DomainAction.read) {
      return schema;
    }
    return {
      ...schema,
      'properties': {...schema['properties']! as Map}
        ..remove('from')
        ..remove('to'),
    };
  }

  static Map<String, Object?> _withReply(Map<String, Object?> schema) => {
    ...schema,
    'properties': {
      // The same short hint everywhere: only on one function, it made the model
      // prefer that function.
      assistantReply: {'type': 'string', 'description': 'Sure, I will ...'},
      ...schema['properties']! as Map,
    },
    'required': [assistantReply, ...?schema['required'] as List?],
  };

  GatewayDecision handle(InferenceToolCall call) =>
      call.name == ActionDirectory.inspectDomain
      ? _inspect(call.arguments['domain'], call.arguments['action'])
      : _request(
          InferenceToolCall(
            name: call.name,
            arguments: {...call.arguments}..remove(assistantReply),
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
    final action = DomainAction.values.asNameMap()[actionName];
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
      'next': _needsItem(action)
          ? 'The ${domain.name} functions are available now. Call a list or '
                'search function first to find the item and its id yourself. '
                'Never ask the user for an id.'
          : 'The ${domain.name} functions are available now. Call the one '
                'you need.',
      if (needsDates) 'dates': ActionValues.describeDates(_clock()),
      if (domain.limitations.isNotEmpty) 'limits': domain.limitations,
    });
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
    final translated = ActionValues.argumentsForTool(call.arguments, schema);
    final problems = [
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
      return _reject(problems.join('; '), schema: schema);
    }
    return ActionRequested(call.name, translated.arguments);
  }

  /// Says plainly that nothing ran, so the model cannot report success.
  GatewayReply _reject(String error, {Map<String, Object?>? schema}) =>
      GatewayReply({
        'status': 'not_executed',
        'error': error,
        if (schema != null) 'parameters': ActionValues.schemaForModel(schema),
      });

  static String _firstSentence(String description) {
    final end = description.indexOf('. ');
    final sentence = end < 0 ? description : description.substring(0, end + 1);
    return sentence.length <= _maxDescriptionChars
        ? sentence
        : '${sentence.substring(0, _maxDescriptionChars - 1)}…';
  }
}
