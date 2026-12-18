import 'package:path/path.dart' as p;

import '../../agent_status.dart';
import '../../../../filesystem/workspace_path.dart';
import '../agent_tool.dart';
import '../filesystem_tool_support.dart';
import '../tool_arguments.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';

class OrganizeFilesTool implements AgentTool {
  @override
  String get name => 'organize_files';

  @override
  String get description =>
      'Move, copy, rename, create a directory, or delete workspace entries. '
      'Files affected by destructive operations are snapshotted first.';

  @override
  String get risk => ToolRisk.destructive;

  @override
  ToolReversibility get reversibility =>
      ToolReversibility.conditionallyReversible;

  @override
  Map<String, Object?> get parameterSchema => {
    'type': 'object',
    'properties': {
      'operation': {
        'type': 'string',
        'enum': ['move', 'copy', 'rename', 'create_directory', 'delete'],
      },
      'source': {'type': 'string', 'minLength': 1},
      'destination': {'type': 'string', 'minLength': 1},
      'path': {'type': 'string', 'minLength': 1},
      'new_name': {'type': 'string', 'minLength': 1},
      'overwrite': {'type': 'boolean'},
      'recursive': {'type': 'boolean'},
      'create_parents': {'type': 'boolean'},
    },
    'required': ['operation'],
    'requiredByOperation': <String, Object?>{
      'move': <String>['source', 'destination'],
      'copy': <String>['source', 'destination'],
      'rename': <String>['path', 'new_name'],
      'create_directory': <String>['path'],
      'delete': <String>['path'],
    },
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => filesystemToolAvailability;

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) {
    final operation = ToolArguments.requireString(arguments, 'operation');
    final overwrite = ToolArguments.optionalBool(arguments, 'overwrite');
    final recursive = ToolArguments.optionalBool(arguments, 'recursive');
    final createParents = ToolArguments.optionalBool(
      arguments,
      'create_parents',
    );

    return runSandbox(() async {
      final fileSystem = context.requireFileSystem();
      switch (operation) {
        case 'move':
          final source = _requiredPath(arguments, 'source');
          final destination = _requiredPath(arguments, 'destination');
          return _move(context, source, destination, overwrite, createParents);
        case 'copy':
          final source = _requiredPath(arguments, 'source');
          final destination = _requiredPath(arguments, 'destination');
          return _copy(context, source, destination, overwrite, createParents);
        case 'rename':
          final path = _requiredPath(arguments, 'path');
          final newName = _requiredName(arguments, 'new_name');
          final destination = WorkspacePath.join(
            p.posix.dirname(path),
            newName,
          );
          return _move(context, path, destination, overwrite, false);
        case 'create_directory':
          final path = _requiredPath(arguments, 'path');
          context.throwIfCancelled();
          await fileSystem.createDirectory(path, recursive: true);
          return ToolResult({
            'operation': operation,
            'path': path,
            'affected_files': 0,
          });
        case 'delete':
          final path = _requiredPath(arguments, 'path');
          if (path == WorkspacePath.root) {
            throw const ToolExecutionException(
              'Refusing to delete the workspace root',
            );
          }
          final affected = await captureBeforeChange(context, path);
          context.throwIfCancelled();
          await fileSystem.delete(path, recursive: recursive);
          return ToolResult({
            'operation': operation,
            'path': path,
            'affected_files': affected,
          });
        default:
          throw ToolExecutionException('Unsupported operation: $operation');
      }
    });
  }

  Future<ToolResult> _move(
    ToolContext context,
    String source,
    String destination,
    bool overwrite,
    bool createParents,
  ) async {
    final fileSystem = context.requireFileSystem();
    if (source == WorkspacePath.root || destination == WorkspacePath.root) {
      throw const ToolExecutionException('Cannot move the workspace root');
    }
    if (source == destination) {
      throw const ToolExecutionException(
        'Source and destination are the same path',
      );
    }
    await rejectSymlink(
      fileSystem,
      source,
      message: 'Cannot move "$source" because it is a symbolic link',
    );
    await rejectSymlink(
      fileSystem,
      destination,
      message: 'Cannot move onto "$destination" because it is a symbolic link',
    );
    final destinationExists = await fileSystem.exists(destination);
    if (destinationExists && !overwrite) {
      throw ToolExecutionException('Destination already exists: $destination');
    }
    final affected = await captureBeforeChange(context, source);
    if (destinationExists) {
      await captureBeforeChange(context, destination);
    }
    context.throwIfCancelled();
    await fileSystem.move(
      source,
      destination,
      overwrite: overwrite,
      createParents: createParents,
    );
    return ToolResult({
      'operation': 'move',
      'source': source,
      'destination': destination,
      'affected_files': affected,
    });
  }

  Future<ToolResult> _copy(
    ToolContext context,
    String source,
    String destination,
    bool overwrite,
    bool createParents,
  ) async {
    final fileSystem = context.requireFileSystem();
    if (source == WorkspacePath.root || destination == WorkspacePath.root) {
      throw const ToolExecutionException('Cannot copy the workspace root');
    }
    if (source == destination) {
      throw const ToolExecutionException(
        'Source and destination are the same path',
      );
    }
    await rejectSymlink(
      fileSystem,
      source,
      message: 'Cannot copy "$source" because it is a symbolic link',
    );
    await rejectSymlink(
      fileSystem,
      destination,
      message: 'Cannot copy onto "$destination" because it is a symbolic link',
    );
    final destinationExists = await fileSystem.exists(destination);
    if (destinationExists && !overwrite) {
      throw ToolExecutionException('Destination already exists: $destination');
    }
    var affected = 0;
    if (destinationExists) {
      affected = await captureBeforeChange(context, destination);
    }
    context.throwIfCancelled();
    await fileSystem.copy(
      source,
      destination,
      overwrite: overwrite,
      createParents: createParents,
    );
    return ToolResult({
      'operation': 'copy',
      'source': source,
      'destination': destination,
      'affected_files': affected,
    });
  }

  String _requiredPath(Map<String, Object?> arguments, String key) {
    return WorkspacePath.normalize(ToolArguments.requireString(arguments, key));
  }

  String _requiredName(Map<String, Object?> arguments, String key) {
    final name = ToolArguments.requireString(arguments, key);
    if (name == '.' ||
        name == '..' ||
        name.contains('/') ||
        name.contains('\\') ||
        name.contains('\u0000')) {
      throw ToolExecutionException('Invalid file name: "$name"');
    }
    return name;
  }
}
