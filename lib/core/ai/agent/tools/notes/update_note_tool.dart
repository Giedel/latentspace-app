import '../../../../notes/notes_service.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../tool_arguments.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';
import 'notes_tool_support.dart';

/// Updates an active note and returns a bounded summary.
class UpdateNoteTool implements AgentTool, FindsTarget {
  UpdateNoteTool(this._notes);

  final NotesService _notes;

  @override
  String get name => 'update_note';

  @override
  String get description =>
      'Update an active note by id. Supply at least one of title or content. '
      'Returns a bounded summary, never the full content.';

  @override
  String get risk => ToolRisk.change;

  @override
  ToolReversibility get reversibility => ToolReversibility.reversible;

  @override
  Map<String, Object?> get parameterSchema => {
    'type': 'object',
    'properties': {
      'id': {
        'type': 'string',
        'minLength': 1,
        'maxLength': NotesToolSupport.maxIdLength,
      },
      'title': {
        'type': 'string',
        'minLength': 1,
        'maxLength': NotesService.maxTitleLength,
      },
      'content': {
        'type': 'string',
        'maxLength': NotesToolSupport.maxWriteContentLength,
      },
    },
    'required': ['id'],
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<TargetMatches> findTargets(String words) async => namedTargets(
    await _notes.findNotes(words),
    (note) => (id: note.id, label: note.title),
  );

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) {
    final id = ToolArguments.requireString(arguments, 'id').trim();
    if (id.isEmpty) {
      throw const ToolValidationException('id must not be blank');
    }
    final title = ToolArguments.optionalString(arguments, 'title');
    final content = ToolArguments.optionalString(arguments, 'content');
    if (title == null && content == null) {
      throw const ToolValidationException(
        'At least one of title or content must be provided',
      );
    }

    return NotesToolSupport.guard(() async {
      if (content != null) await _requireFullyReadable(id);
      context.throwIfCancelled();
      final note = await _notes.updateNote(
        id,
        title: title,
        content: content,
        journal: JournalContext(taskId: context.requireTaskId()),
      );
      return ToolResult(NotesToolSupport.updatedResult(note));
    });
  }

  /// Refuses to replace text the model cannot have read in full.
  ///
  /// [ReadNoteTool] cuts long notes, so replacing the content of one would
  /// silently drop everything after the cut.
  Future<void> _requireFullyReadable(String id) async {
    final note = await _notes.getActiveNote(id);
    if (note == null || !NotesToolSupport.isTruncated(note)) return;
    throw const ToolValidationException(
      'This note is too long to be read in full, so replacing its content '
      'would lose text. Its title can still be changed. To change the text, '
      'the user has to edit the note in the Library.',
    );
  }
}
