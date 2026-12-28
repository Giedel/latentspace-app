import '../../runtime/interfaces/inference_turn.dart';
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

/// Tracks which domain the model has open during one request.
///
/// Only the open domain's tools are declared, so the request stays small. The
/// gateway never runs a tool.
class ActionGateway {
  ActionGateway(this.directory, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  /// Enough for a request that spans several domains, with a bound on loops.
  static const maxInspections = 4;

  static const _maxDescriptionChars = 90;

  final ActionDirectory directory;
  final DateTime Function() _clock;

  ActionDomain? _open;
  int _inspections = 0;

  ActionDomain? get openDomain => _open;

  /// Functions to declare in the next model step.
  List<InferenceToolDeclaration> get declarations => [
    directory.inspectDeclaration,
    for (final tool in _open?.tools ?? const [])
      InferenceToolDeclaration(
        name: tool.name,
        description: _firstSentence(tool.description),
        parameters: ActionValues.schemaForModel(tool.parameterSchema),
      ),
  ];

  GatewayDecision handle(InferenceToolCall call) =>
      call.name == ActionDirectory.inspectDomain
      ? _inspect(call.arguments['domain'])
      : _request(call);

  GatewayDecision _inspect(Object? name) {
    final domain = directory.find(name);
    if (domain == null) {
      return _reject(
        'Unknown domain. Use one of: '
        '${directory.domains.map((domain) => domain.name).join(', ')}.',
      );
    }
    if (!identical(domain, _open)) {
      if (_inspections >= maxInspections) {
        return _reject(
          'No more domains can be opened for this request. Answer with what '
          'you have and say what is missing.',
        );
      }
      _inspections++;
      _open = domain;
    }
    final needsDates = domain.tools.any(
      (tool) => ActionValues.usesDates(tool.parameterSchema),
    );
    return GatewayReply({
      'status': 'opened',
      'next':
          'The ${domain.name} functions are available now. Call the one '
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
    if (!identical(owner, _open)) {
      return _reject(
        '${call.name} belongs to ${owner.name}. Call inspectDomain with '
        '${owner.name} first.',
      );
    }
    final schema = owner.tools
        .firstWhere((tool) => tool.name == call.name)
        .parameterSchema;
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
