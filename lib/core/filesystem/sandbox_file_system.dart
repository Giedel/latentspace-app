import 'dart:typed_data';

import 'file_system_entry.dart';

/// Thrown by a [SandboxFileSystem] for operational failures such as missing
/// files, type mismatches, or size limits.
class SandboxFileSystemException implements Exception {
  const SandboxFileSystemException(this.message);

  final String message;

  @override
  String toString() => 'SandboxFileSystemException: $message';
}

/// A filesystem restricted to a single workspace root.
///
/// All paths are relative to that root. Implementations must reject absolute
/// paths, parent traversal, and any symlink that resolves outside the root.
///
/// Symbolic link rules:
/// - Operations never follow a link out of the workspace.
/// - Mutation methods (`writeBytes`, `writeText`, `createDirectory`, `copy`)
///   refuse to run when the final path component is a symbolic link, so a
///   write can never land on a link's target.
/// - `exists`, `stat`, `delete`, `readSymlink`, and `move` treat the final
///   component as the entry itself: broken links and links that point outside
///   the workspace can still be inspected, moved, and deleted (deleting a link
///   removes only the link, never its target).
/// - Reads may follow a final link only when its target stays inside the
///   workspace.
///
/// The temporary-directory backend implements this for development and tests.
/// A future Android SAF backend will implement the same interface without
/// changes to tools or the agent engine.
abstract interface class SandboxFileSystem {
  /// Whether [relativePath] exists. Symbolic links exist as links, even when
  /// broken or pointing outside the workspace.
  Future<bool> exists(String relativePath);

  /// Metadata for [relativePath] without following a final symbolic link:
  /// links are reported as [FileSystemEntryType.symlink] entries.
  Future<FileSystemEntry> stat(String relativePath);

  /// Lists [relativePath]. When [recursive] is true, all descendants are
  /// returned as flat entries. Symbolic links are never followed; they are
  /// returned only when [includeSymlinks] is true.
  Future<List<FileSystemEntry>> list(
    String relativePath, {
    bool recursive = false,
    bool includeSymlinks = false,
  });

  /// Reads raw bytes. A final symbolic link is followed only when its target
  /// stays inside the workspace. Throws [SandboxFileSystemException] when the
  /// file is larger than [maxBytes].
  Future<Uint8List> readBytes(String relativePath, {int? maxBytes});

  /// Reads UTF-8 text. Throws [SandboxFileSystemException] for invalid UTF-8.
  Future<String> readText(String relativePath, {int? maxBytes});

  /// Writes bytes. Throws [SandboxFileSystemException] when the final path
  /// component is a symbolic link instead of writing through it.
  Future<void> writeBytes(
    String relativePath,
    List<int> bytes, {
    bool createParents = false,
  });

  /// Writes UTF-8 text with the same symbolic link rules as [writeBytes].
  Future<void> writeText(
    String relativePath,
    String contents, {
    bool createParents = false,
  });

  /// Creates a directory. Refuses to run over a symbolic link at [relativePath].
  Future<void> createDirectory(String relativePath, {bool recursive = true});

  /// Creates a symbolic link at [relativePath] pointing at [target].
  ///
  /// The target may be broken or point outside the workspace; such links stay
  /// inspectable and deletable, while every read or write through them is
  /// rejected.
  Future<void> createSymlink(String relativePath, String target);

  /// Returns the raw target of the symbolic link at [relativePath] without
  /// following it or validating where the target points.
  Future<String> readSymlink(String relativePath);

  /// Moves a file or directory. The source and destination are treated as the
  /// entries themselves: symbolic links are moved as links, and an existing
  /// link at the destination is replaced without following it when
  /// [overwrite] is true. Overwriting an existing directory is rejected.
  Future<void> move(
    String sourcePath,
    String destinationPath, {
    bool overwrite = false,
    bool createParents = false,
  });

  /// Copies a single file. Directory copying is not supported, and symbolic
  /// links are refused as both source and destination.
  Future<void> copy(
    String sourcePath,
    String destinationPath, {
    bool overwrite = false,
    bool createParents = false,
  });

  /// Deletes [relativePath]. A symbolic link is deleted as the link itself;
  /// its target is never touched. Throws when [recursive] is false and the
  /// path is a non-empty directory.
  Future<void> delete(String relativePath, {bool recursive = false});
}
