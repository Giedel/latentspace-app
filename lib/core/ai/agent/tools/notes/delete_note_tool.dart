import '../../../../notes/notes_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../change_check.dart';
import '../tool_arguments.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';
import 'notes_tool_support.dart';

/// Soft-deletes an active note.
class DeleteNoteTool
    implements AgentTool, ChecksChange, NamesTarget, FindsTarget {
  DeleteNoteTool(this._notes);

  final NotesService _notes;

  @override
  String get name => 'delete_note';

  @override
  String get description =>
      'Soft-delete an active note by id. The note remains stored and '
      'recoverable; this tool never permanently deletes it.';

  @override
  String get risk => ToolRisk.destructive;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.notes,
    ToolOperation.delete,
    RepeatEffect.sets,
  );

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
    },
    'required': ['id'],
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<String?> targetName(Map<String, Object?> arguments) async {
    return (await _notes.getActiveNote('${arguments['id']}'))?.title;
  }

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

    return NotesToolSupport.guard(() async {
      final note = await _notes.getActiveNote(id);
      if (note == null) {
        throw const ToolExecutionException(
          'Note not found or no longer active',
        );
      }
      context.throwIfCancelled();
      await _notes.softDeleteNote(
        id,
        journal: JournalContext(taskId: context.requireTaskId()),
      );
      return ToolResult({'id': note.id, 'title': note.title, 'deleted': true});
    });
  }

  @override
  Future<Object?> stored(ToolContext context, Map<String, Object?> arguments) =>
      _notes.getActiveNote(ToolArguments.requireString(arguments, 'id').trim());

  @override
  ChangeState compare(
    Map<String, Object?> arguments, {
    required Object? before,
    required Object? after,
    required ToolResult? result,
  }) => deletedState(before, after);
}
