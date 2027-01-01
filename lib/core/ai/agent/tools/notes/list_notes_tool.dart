import '../../../../notes/notes_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../tool_arguments.dart';
import '../tool_reversibility.dart';
import 'notes_tool_support.dart';

/// Lists active notes with bounded summaries.
class ListNotesTool implements AgentTool {
  ListNotesTool(this._notes);

  final NotesService _notes;

  @override
  String get name => 'list_notes';

  @override
  String get description =>
      'Show notes, newest first. Returns bounded summaries only; use '
      'read_note to read a selected note.';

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
      'limit': {
        'type': 'integer',
        'minimum': 1,
        'maximum': NotesToolSupport.maxResultLimit,
      },
    },
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) {
    final limit =
        ToolArguments.optionalInt(arguments, 'limit') ??
        NotesToolSupport.defaultResultLimit;

    return NotesToolSupport.guard(() async {
      final notes = await _notes.listActiveNotes(limit: limit);
      return ToolResult(NotesToolSupport.listResult(notes));
    });
  }
}
