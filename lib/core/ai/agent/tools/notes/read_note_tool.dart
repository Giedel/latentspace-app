import '../../../../notes/notes_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../tool_arguments.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';
import 'notes_tool_support.dart';

/// Reads one active note with bounded content.
class ReadNoteTool implements AgentTool {
  ReadNoteTool(this._notes);

  static const int maxIdLength = 64;

  final NotesService _notes;

  @override
  String get name => 'read_note';

  @override
  String get description =>
      'Read one active note by id. Long notes are returned in parts; pass '
      'part to read the next part.';

  @override
  String get risk => ToolRisk.safe;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.notes,
    ToolOperation.read,
    RepeatEffect.reads,
  );

  @override
  ToolReversibility get reversibility => ToolReversibility.noSideEffects;

  @override
  Map<String, Object?> get parameterSchema => {
    'type': 'object',
    'properties': {
      'id': {'type': 'string', 'minLength': 1, 'maxLength': maxIdLength},
      'part': {'type': 'integer', 'minimum': 1},
    },
    'required': ['id'],
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) {
    final id = ToolArguments.requireString(arguments, 'id').trim();
    if (id.isEmpty) {
      throw const ToolValidationException('id must not be blank');
    }
    final part = ToolArguments.optionalInt(arguments, 'part') ?? 1;

    return NotesToolSupport.guard(() async {
      final note = await _notes.getActiveNote(id);
      if (note == null) {
        throw const ToolExecutionException(
          'Note not found or no longer active',
        );
      }
      return ToolResult(NotesToolSupport.detail(note, part: part));
    });
  }
}
