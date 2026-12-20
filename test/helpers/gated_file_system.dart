import 'dart:typed_data';

import 'package:latentspace/core/filesystem/file_system_entry.dart';
import 'package:latentspace/core/filesystem/sandbox_file_system.dart';

/// Delegating filesystem that lets tests hook specific operations.
///
/// Hooks run after the real operation returns unless documented otherwise, so
/// tests can cancel a token at an exact, deterministic point without timers.
class GatedFileSystem implements SandboxFileSystem {
  GatedFileSystem(this._inner);

  final SandboxFileSystem _inner;

  /// Awaited before the real move starts. Used to hold a move open.
  Future<void> Function()? beforeMove;

  /// Called after a successful text read.
  Future<void> Function(String path)? afterReadText;

  /// Called after a successful text write.
  Future<void> Function(String path)? afterWriteText;

  /// Called after a successful stat.
  Future<void> Function(String path)? afterStat;

  int textReads = 0;
  int moves = 0;

  /// Ordered log of mutating calls, used to pin reversal ordering.
  final List<String> calls = [];

  @override
  Future<bool> exists(String relativePath) => _inner.exists(relativePath);

  @override
  Future<FileSystemEntry> stat(String relativePath) async {
    final entry = await _inner.stat(relativePath);
    await afterStat?.call(relativePath);
    return entry;
  }

  @override
  Future<List<FileSystemEntry>> list(
    String relativePath, {
    bool recursive = false,
    bool includeSymlinks = false,
  }) {
    return _inner.list(
      relativePath,
      recursive: recursive,
      includeSymlinks: includeSymlinks,
    );
  }

  @override
  Future<Uint8List> readBytes(String relativePath, {int? maxBytes}) {
    return _inner.readBytes(relativePath, maxBytes: maxBytes);
  }

  @override
  Future<String> readText(String relativePath, {int? maxBytes}) async {
    final text = await _inner.readText(relativePath, maxBytes: maxBytes);
    textReads++;
    await afterReadText?.call(relativePath);
    return text;
  }

  @override
  Future<void> writeBytes(
    String relativePath,
    List<int> bytes, {
    bool createParents = false,
  }) {
    calls.add('write:$relativePath');
    return _inner.writeBytes(
      relativePath,
      bytes,
      createParents: createParents,
    );
  }

  @override
  Future<void> writeText(
    String relativePath,
    String contents, {
    bool createParents = false,
  }) async {
    await _inner.writeText(
      relativePath,
      contents,
      createParents: createParents,
    );
    await afterWriteText?.call(relativePath);
  }

  @override
  Future<void> createDirectory(String relativePath, {bool recursive = true}) {
    calls.add('mkdir:$relativePath');
    return _inner.createDirectory(relativePath, recursive: recursive);
  }

  @override
  Future<void> createSymlink(String relativePath, String target) {
    calls.add('symlink:$relativePath');
    return _inner.createSymlink(relativePath, target);
  }

  @override
  Future<String> readSymlink(String relativePath) {
    return _inner.readSymlink(relativePath);
  }

  @override
  Future<void> move(
    String sourcePath,
    String destinationPath, {
    bool overwrite = false,
    bool createParents = false,
  }) async {
    moves++;
    final gate = beforeMove;
    if (gate != null) {
      await gate();
    }
    return _inner.move(
      sourcePath,
      destinationPath,
      overwrite: overwrite,
      createParents: createParents,
    );
  }

  @override
  Future<void> copy(
    String sourcePath,
    String destinationPath, {
    bool overwrite = false,
    bool createParents = false,
  }) {
    return _inner.copy(
      sourcePath,
      destinationPath,
      overwrite: overwrite,
      createParents: createParents,
    );
  }

  @override
  Future<void> delete(String relativePath, {bool recursive = false}) {
    calls.add('delete:$relativePath');
    return _inner.delete(relativePath, recursive: recursive);
  }
}
