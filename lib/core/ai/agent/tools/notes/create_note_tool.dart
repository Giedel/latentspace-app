import '../../../../notes/notes_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../change_check.dart';
import '../tool_arguments.dart';
import '../tool_reversibility.dart';
import 'notes_tool_support.dart';

/// Creates a new note and returns a bounded summary.
class CreateNoteTool implements AgentTool, ChecksChange {
  CreateNoteTool(this._notes);

  final NotesService _notes;

  @override
  String get name => 'create_note';

  @override
  String get description =>
      'Create a new note. The content may be Markdown. The title is optional and is derived from the first '
      'content line when omitted. Always creates a new note. Returns a bounded '
      'summary, never the full content.';

  @override
  String get risk => ToolRisk.change;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.notes,
    ToolOperation.add,
    RepeatEffect.adds,
  );

  @override
  ToolReversibility get reversibility => ToolReversibility.reversible;

  @override
  Map<String, Object?> get parameterSchema => {
    'type': 'object',
    'properties': {
      'content': {
        'type': 'string',
        'maxLength': NotesToolSupport.maxWriteContentLength,
      },
      'title': {
        'type': 'string',
        'minLength': 1,
        'maxLength': NotesService.maxTitleLength,
      },
    },
    'required': ['content'],
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) {
    final content = ToolArguments.requireString(arguments, 'content');
    final title = ToolArguments.optionalString(arguments, 'title');

    return NotesToolSupport.guard(() async {
      context.throwIfCancelled();
      final (content: text, :richContent) = NotesToolSupport.contentFrom(
        content,
      );
      final note = await _notes.createNote(
        id: context.toolCallId,
        title: title,
        content: text,
        richContent: richContent,
        journal: JournalContext(taskId: context.requireTaskId()),
      );
      return ToolResult(NotesToolSupport.createdResult(note));
    });
  }

  @override
  Future<Object?> stored(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final id = context.toolCallId;
    return id == null ? null : _notes.getActiveNote(id);
  }

  @override
  ChangeState compare(
    Map<String, Object?> arguments, {
    required Object? before,
    required Object? after,
    required ToolResult? result,
  }) => NotesToolSupport.compare(after, arguments);
}
