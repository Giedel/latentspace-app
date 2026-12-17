import '../../../../notes/notes_service.dart';
import '../agent_tool.dart';
import 'create_note_tool.dart';
import 'delete_note_tool.dart';
import 'list_notes_tool.dart';
import 'read_note_tool.dart';
import 'search_notes_tool.dart';
import 'update_note_tool.dart';

/// Builds the Notes tools currently exposed to the agent.
List<AgentTool> createNotesTools(NotesService notesService) => [
  ListNotesTool(notesService),
  SearchNotesTool(notesService),
  ReadNoteTool(notesService),
  CreateNoteTool(notesService),
  UpdateNoteTool(notesService),
  DeleteNoteTool(notesService),
];
