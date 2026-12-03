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
/// The temporary-directory backend implements this for development and tests.
/// A future Android SAF backend will implement the same interface without
/// changes to tools or the agent engine.
abstract interface class SandboxFileSystem {
  Future<bool> exists(String relativePath);

  Future<FileSystemEntry> stat(String relativePath);

  /// Lists [relativePath]. When [recursive] is true, all descendants are
  /// returned as flat entries. Symbolic links are never followed or returned
  /// unless [includeSymlinks] is true.
  Future<List<FileSystemEntry>> list(
    String relativePath, {
    bool recursive = false,
    bool includeSymlinks = false,
  });

  /// Reads raw bytes. Throws [SandboxFileSystemException] when the file is
  /// larger than [maxBytes].
  Future<Uint8List> readBytes(String relativePath, {int? maxBytes});

  /// Reads UTF-8 text. Throws [SandboxFileSystemException] for invalid UTF-8.
  Future<String> readText(String relativePath, {int? maxBytes});

  Future<void> writeBytes(
    String relativePath,
    List<int> bytes, {
    bool createParents = false,
  });

  Future<void> writeText(
    String relativePath,
    String contents, {
    bool createParents = false,
  });

  Future<void> createDirectory(String relativePath, {bool recursive = true});

  Future<void> createSymlink(String relativePath, String target);

  Future<String> readSymlink(String relativePath);

  /// Moves a file or directory. When [overwrite] is true an existing file at
  /// the destination is replaced; overwriting an existing directory is
  /// rejected.
  Future<void> move(
    String sourcePath,
    String destinationPath, {
    bool overwrite = false,
    bool createParents = false,
  });

  /// Copies a single file. Directory copying is not supported.
  Future<void> copy(
    String sourcePath,
    String destinationPath, {
    bool overwrite = false,
    bool createParents = false,
  });

  Future<void> delete(String relativePath, {bool recursive = false});
}
