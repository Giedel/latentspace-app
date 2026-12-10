import 'filesystem/create_file_tool.dart';
import 'filesystem/edit_file_tool.dart';
import 'filesystem/organize_files_tool.dart';
import 'filesystem/read_file_tool.dart';
import 'filesystem/search_files_tool.dart';
import 'tool_registry.dart';

/// Names of tools that require an available sandbox filesystem.
const filesystemToolNames = <String>{
  'read_file',
  'create_file',
  'edit_file',
  'organize_files',
  'search_files',
};

/// Registry containing the Phase B filesystem toolset.
///
/// Terminal tools and Android SAF-specific tools are intentionally absent.
ToolRegistry createFilesystemToolRegistry() {
  final registry = ToolRegistry()
    ..register(ReadFileTool())
    ..register(CreateFileTool())
    ..register(EditFileTool())
    ..register(OrganizeFilesTool())
    ..register(SearchFilesTool());
  return registry;
}
