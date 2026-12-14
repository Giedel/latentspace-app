import 'dart:typed_data';

import 'file_system_entry.dart';
import 'sandbox_file_system.dart';

/// A filesystem that rejects every operation.
///
/// Workspace-free agent tasks still need a [ToolContext], but they do not have
/// a filesystem. Filesystem tools are hidden from those tasks and this backend
/// guarantees any accidental access fails instead of reaching device storage.
class UnavailableFileSystem implements SandboxFileSystem {
  const UnavailableFileSystem();

  Never _deny() {
    throw const SandboxFileSystemException(
      'No workspace filesystem is available for this task',
    );
  }

  @override
  Future<bool> exists(String relativePath) async => _deny();

  @override
  Future<FileSystemEntry> stat(String relativePath) async => _deny();

  @override
  Future<List<FileSystemEntry>> list(
    String relativePath, {
    bool recursive = false,
    bool includeSymlinks = false,
  }) async => _deny();

  @override
  Future<Uint8List> readBytes(String relativePath, {int? maxBytes}) async =>
      _deny();

  @override
  Future<String> readText(String relativePath, {int? maxBytes}) async =>
      _deny();

  @override
  Future<void> writeBytes(
    String relativePath,
    List<int> bytes, {
    bool createParents = false,
  }) async => _deny();

  @override
  Future<void> writeText(
    String relativePath,
    String contents, {
    bool createParents = false,
  }) async => _deny();

  @override
  Future<void> createDirectory(
    String relativePath, {
    bool recursive = true,
  }) async => _deny();

  @override
  Future<void> createSymlink(String relativePath, String target) async =>
      _deny();

  @override
  Future<String> readSymlink(String relativePath) async => _deny();

  @override
  Future<void> move(
    String sourcePath,
    String destinationPath, {
    bool overwrite = false,
    bool createParents = false,
  }) async => _deny();

  @override
  Future<void> copy(
    String sourcePath,
    String destinationPath, {
    bool overwrite = false,
    bool createParents = false,
  }) async => _deny();

  @override
  Future<void> delete(String relativePath, {bool recursive = false}) async =>
      _deny();
}
