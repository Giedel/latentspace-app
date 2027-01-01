import '../../../../database/app_database.dart' show Note;
import '../../../../notes/notes_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../change_check.dart';
import '../tool_arguments.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';
import 'notes_tool_support.dart';

/// Updates an active note and returns a bounded summary.
class UpdateNoteTool implements AgentTool, ChecksChange, FindsTarget {
  UpdateNoteTool(this._notes);

  final NotesService _notes;

  @override
  String get name => 'update_note';

  @override
  String get description =>
      'Update an active note by id. Supply at least one of title, content or '
      'pinned. The content may be Markdown and replaces the whole text. '
      'Returns a bounded summary, never the full content.';

  @override
  String get risk => ToolRisk.change;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.notes,
    ToolOperation.change,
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
      'title': {
        'type': 'string',
        'minLength': 1,
        'maxLength': NotesService.maxTitleLength,
      },
      'content': {
        'type': 'string',
        'maxLength': NotesToolSupport.maxWriteContentLength,
      },
      'pinned': {'type': 'boolean'},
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
    final isPinned = arguments['pinned'] == null
        ? null
        : ToolArguments.optionalBool(arguments, 'pinned');
    if (title == null && content == null && isPinned == null) {
      throw const ToolValidationException(
        'At least one of title, content or pinned must be provided',
      );
    }

    return NotesToolSupport.guard(() async {
      final before = content == null ? null : await _notes.getActiveNote(id);
      if (before != null) _requireFullyReadable(before);
      context.throwIfCancelled();
      // Text sent back as it was read keeps its exact formatting.
      final isSame =
          before != null && NotesToolSupport.readableContent(before) == content;
      final written = content == null || isSame
          ? null
          : NotesToolSupport.contentFrom(content);
      final note = await _notes.updateNote(
        id,
        title: title,
        content: written?.content,
        richContent: written?.richContent,
        isPinned: isPinned,
        journal: JournalContext(taskId: context.requireTaskId()),
      );
      return ToolResult({
        ...NotesToolSupport.updatedResult(note),
        if (before?.richContent != null && note.richContent == null)
          'formatting_removed': true,
      });
    });
  }

  /// Refuses to replace text the model cannot have read in full.
  ///
  /// [ReadNoteTool] cuts long notes, so replacing the content of one would
  /// silently drop everything after the cut.
  void _requireFullyReadable(Note note) {
    if (!NotesToolSupport.isTruncated(note)) return;
    throw const ToolValidationException(
      'This note is too long to be read in full, so replacing its content '
      'would lose text. Its title can still be changed. To change the text, '
      'the user has to edit the note in Notes.',
    );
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
  }) => NotesToolSupport.compare(after, arguments);
}
