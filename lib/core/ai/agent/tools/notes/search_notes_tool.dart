import '../../../../notes/notes_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../tool_arguments.dart';
import '../tool_reversibility.dart';
import 'notes_tool_support.dart';

/// Searches active notes and returns bounded excerpts.
class SearchNotesTool implements AgentTool {
  SearchNotesTool(this._notes);

  final NotesService _notes;

  @override
  String get name => 'search_notes';

  @override
  String get description =>
      'Search the saved notes, not the web. Returns bounded excerpts with '
      'note ids that can be passed to read_note.';

  @override
  String get risk => ToolRisk.safe;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.notes,
    ToolOperation.find,
    RepeatEffect.reads,
    isCommon: true,
  );

  @override
  ToolReversibility get reversibility => ToolReversibility.noSideEffects;

  @override
  Map<String, Object?> get parameterSchema => {
    'type': 'object',
    'properties': {
      'query': {
        'type': 'string',
        'minLength': 1,
        'maxLength': NotesToolSupport.maxSearchQueryLength,
      },
      'limit': {
        'type': 'integer',
        'minimum': 1,
        'maximum': NotesToolSupport.maxResultLimit,
      },
    },
    'required': ['query'],
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) {
    final query = ToolArguments.requireString(arguments, 'query').trim();
    final limit =
        ToolArguments.optionalInt(arguments, 'limit') ??
        NotesToolSupport.defaultResultLimit;
    if (query.isEmpty) {
      return Future.value(
        ToolResult(NotesToolSupport.searchResult(query, const [])),
      );
    }

    return NotesToolSupport.guard(() async {
      final notes = await _notes.searchActiveNotes(query, limit: limit);
      return ToolResult(NotesToolSupport.searchResult(query, notes));
    });
  }
}
