import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'file_system_entry.dart';
import 'sandbox_file_system.dart';
import 'workspace_path.dart';

/// Development/test backend that stores a workspace in a temporary directory.
///
/// This is intentionally not the Android backend. A future SAF implementation
/// will implement [SandboxFileSystem] and reuse the same path rules.
class TempDirectoryFileSystem implements SandboxFileSystem {
  TempDirectoryFileSystem._(this._root, this._canonicalRoot);

  final Directory _root;
  final String _canonicalRoot;

  /// Creates (if needed) and canonicalizes [root].
  static Future<TempDirectoryFileSystem> open(Directory root) async {
    await root.create(recursive: true);
    final canonicalRoot = await root.resolveSymbolicLinks();
    return TempDirectoryFileSystem._(root, canonicalRoot);
  }

  String get rootPath => _root.path;

  @override
  Future<bool> exists(String relativePath) async {
    final candidate = await _resolve(relativePath);
    final type = await FileSystemEntity.type(candidate, followLinks: false);
    return type != FileSystemEntityType.notFound;
  }

  @override
  Future<FileSystemEntry> stat(String relativePath) async {
    final normalized = WorkspacePath.normalize(relativePath);
    final candidate = await _resolve(normalized);
    final type = await FileSystemEntity.type(candidate, followLinks: false);
    if (type == FileSystemEntityType.notFound) {
      throw SandboxFileSystemException('Path not found: $normalized');
    }
    if (type == FileSystemEntityType.link) {
      return FileSystemEntry(
        relativePath: normalized,
        name: p.basename(candidate),
        type: FileSystemEntryType.symlink,
        sizeBytes: 0,
        modifiedAt: DateTime.now(),
      );
    }
    if (type != FileSystemEntityType.file &&
        type != FileSystemEntityType.directory) {
      throw SandboxFileSystemException(
        'Unsupported filesystem entry type at: $normalized',
      );
    }
    final entityStat = await File(candidate).stat();
    return FileSystemEntry(
      relativePath: normalized,
      name: normalized == WorkspacePath.root ? '' : p.basename(candidate),
      type: type == FileSystemEntityType.directory
          ? FileSystemEntryType.directory
          : FileSystemEntryType.file,
      sizeBytes: type == FileSystemEntityType.file ? entityStat.size : 0,
      modifiedAt: entityStat.modified,
    );
  }

  @override
  Future<List<FileSystemEntry>> list(
    String relativePath, {
    bool recursive = false,
    bool includeSymlinks = false,
  }) async {
    final normalized = WorkspacePath.normalize(relativePath);
    final candidate = await _resolve(normalized);
    final type = await FileSystemEntity.type(candidate, followLinks: false);
    if (type != FileSystemEntityType.directory) {
      throw SandboxFileSystemException('Not a directory: $normalized');
    }

    final entries = <FileSystemEntry>[];
    await for (final entity in Directory(
      candidate,
    ).list(recursive: recursive, followLinks: false)) {
      if (entity is Link) {
        if (!includeSymlinks) {
          continue;
        }
        entries.add(
          FileSystemEntry(
            relativePath: _relativePath(entity.path),
            name: p.basename(entity.path),
            type: FileSystemEntryType.symlink,
            sizeBytes: 0,
            modifiedAt: DateTime.now(),
          ),
        );
        continue;
      }
      final entityType = await FileSystemEntity.type(
        entity.path,
        followLinks: false,
      );
      if (entityType != FileSystemEntityType.file &&
          entityType != FileSystemEntityType.directory) {
        continue;
      }
      final entityStat = await entity.stat();
      entries.add(
        FileSystemEntry(
          relativePath: _relativePath(entity.path),
          name: p.basename(entity.path),
          type: entityType == FileSystemEntityType.directory
              ? FileSystemEntryType.directory
              : FileSystemEntryType.file,
          sizeBytes: entityType == FileSystemEntityType.file
              ? entityStat.size
              : 0,
          modifiedAt: entityStat.modified,
        ),
      );
    }
    entries.sort((a, b) => a.relativePath.compareTo(b.relativePath));
    return entries;
  }

  @override
  Future<Uint8List> readBytes(String relativePath, {int? maxBytes}) async {
    final normalized = WorkspacePath.normalize(relativePath);
    final candidate = await _resolve(normalized);
    final type = await FileSystemEntity.type(candidate, followLinks: true);
    if (type != FileSystemEntityType.file) {
      throw SandboxFileSystemException('Not a file: $normalized');
    }
    if (maxBytes != null) {
      final length = await File(candidate).length();
      if (length > maxBytes) {
        throw SandboxFileSystemException(
          'File "$normalized" is $length bytes, exceeding limit of $maxBytes',
        );
      }
    }
    return File(candidate).readAsBytes();
  }

  @override
  Future<String> readText(String relativePath, {int? maxBytes}) async {
    final bytes = await readBytes(relativePath, maxBytes: maxBytes);
    try {
      return utf8.decode(bytes);
    } on FormatException {
      throw SandboxFileSystemException(
        'File is not valid UTF-8: ${WorkspacePath.normalize(relativePath)}',
      );
    }
  }

  @override
  Future<void> writeBytes(
    String relativePath,
    List<int> bytes, {
    bool createParents = false,
  }) async {
    final normalized = WorkspacePath.normalize(relativePath);
    final candidate = await _resolve(normalized);
    final type = await FileSystemEntity.type(candidate, followLinks: true);
    if (type == FileSystemEntityType.directory) {
      throw SandboxFileSystemException(
        'Cannot write to a directory: $normalized',
      );
    }
    await _ensureParentExists(candidate, createParents: createParents);
    await File(candidate).writeAsBytes(bytes, flush: true);
  }

  @override
  Future<void> writeText(
    String relativePath,
    String contents, {
    bool createParents = false,
  }) {
    return writeBytes(
      relativePath,
      utf8.encode(contents),
      createParents: createParents,
    );
  }

  @override
  Future<void> createDirectory(
    String relativePath, {
    bool recursive = true,
  }) async {
    final normalized = WorkspacePath.normalize(relativePath);
    final candidate = await _resolve(normalized);
    final type = await FileSystemEntity.type(candidate, followLinks: true);
    if (type == FileSystemEntityType.directory) {
      return;
    }
    if (type != FileSystemEntityType.notFound) {
      throw SandboxFileSystemException('A file already exists at: $normalized');
    }
    await Directory(candidate).create(recursive: recursive);
  }

  @override
  Future<void> createSymlink(String relativePath, String target) async {
    final normalized = WorkspacePath.normalize(relativePath);
    final candidate = await _resolve(normalized);
    final type = await FileSystemEntity.type(candidate, followLinks: false);
    if (type != FileSystemEntityType.notFound) {
      throw SandboxFileSystemException('A path already exists at: $normalized');
    }
    await Link(candidate).create(target);
  }

  @override
  Future<String> readSymlink(String relativePath) async {
    final normalized = WorkspacePath.normalize(relativePath);
    final candidate = await _resolve(normalized);
    final type = await FileSystemEntity.type(candidate, followLinks: false);
    if (type != FileSystemEntityType.link) {
      throw SandboxFileSystemException('Not a symbolic link: $normalized');
    }
    return Link(candidate).target();
  }

  @override
  Future<void> move(
    String sourcePath,
    String destinationPath, {
    bool overwrite = false,
    bool createParents = false,
  }) async {
    final source = WorkspacePath.normalize(sourcePath);
    final destination = WorkspacePath.normalize(destinationPath);
    if (source == WorkspacePath.root || destination == WorkspacePath.root) {
      throw const SandboxFileSystemException('Cannot move the workspace root');
    }
    final sourceCandidate = await _resolve(source);
    final destinationCandidate = await _resolve(destination);
    final sourceType = await FileSystemEntity.type(
      sourceCandidate,
      followLinks: false,
    );
    if (sourceType == FileSystemEntityType.notFound) {
      throw SandboxFileSystemException('Source not found: $source');
    }

    final destinationType = await FileSystemEntity.type(
      destinationCandidate,
      followLinks: true,
    );
    if (destinationType != FileSystemEntityType.notFound) {
      if (!overwrite) {
        throw SandboxFileSystemException(
          'Destination already exists: $destination',
        );
      }
      if (destinationType == FileSystemEntityType.directory) {
        throw SandboxFileSystemException(
          'Overwriting a directory is not supported: $destination',
        );
      }
      await File(destinationCandidate).delete();
    }
    await _ensureParentExists(
      destinationCandidate,
      createParents: createParents,
    );

    switch (sourceType) {
      case FileSystemEntityType.directory:
        await Directory(sourceCandidate).rename(destinationCandidate);
      case FileSystemEntityType.link:
        await Link(sourceCandidate).rename(destinationCandidate);
      default:
        await File(sourceCandidate).rename(destinationCandidate);
    }
  }

  @override
  Future<void> copy(
    String sourcePath,
    String destinationPath, {
    bool overwrite = false,
    bool createParents = false,
  }) async {
    final source = WorkspacePath.normalize(sourcePath);
    final destination = WorkspacePath.normalize(destinationPath);
    if (source == WorkspacePath.root || destination == WorkspacePath.root) {
      throw const SandboxFileSystemException('Cannot copy the workspace root');
    }
    final sourceCandidate = await _resolve(source);
    final destinationCandidate = await _resolve(destination);
    final sourceType = await FileSystemEntity.type(
      sourceCandidate,
      followLinks: true,
    );
    if (sourceType != FileSystemEntityType.file) {
      throw SandboxFileSystemException('Only files can be copied: $source');
    }
    final destinationType = await FileSystemEntity.type(
      destinationCandidate,
      followLinks: true,
    );
    if (destinationType != FileSystemEntityType.notFound && !overwrite) {
      throw SandboxFileSystemException(
        'Destination already exists: $destination',
      );
    }
    if (destinationType == FileSystemEntityType.directory) {
      throw SandboxFileSystemException(
        'Cannot overwrite a directory: $destination',
      );
    }
    await _ensureParentExists(
      destinationCandidate,
      createParents: createParents,
    );
    await File(sourceCandidate).copy(destinationCandidate);
  }

  @override
  Future<void> delete(String relativePath, {bool recursive = false}) async {
    final normalized = WorkspacePath.normalize(relativePath);
    if (normalized == WorkspacePath.root) {
      throw const SandboxFileSystemException(
        'Cannot delete the workspace root',
      );
    }
    final candidate = await _resolve(normalized);
    final type = await FileSystemEntity.type(candidate, followLinks: false);
    switch (type) {
      case FileSystemEntityType.directory:
        await Directory(candidate).delete(recursive: recursive);
      case FileSystemEntityType.link:
        await Link(candidate).delete();
      case FileSystemEntityType.file:
        await File(candidate).delete();
      default:
        throw SandboxFileSystemException('Path not found: $normalized');
    }
  }

  Future<void> _ensureParentExists(
    String candidatePath, {
    required bool createParents,
  }) async {
    final parent = Directory(p.dirname(candidatePath));
    if (await parent.exists()) {
      return;
    }
    if (!createParents) {
      throw SandboxFileSystemException(
        'Parent directory does not exist: ${_relativePath(parent.path)}',
      );
    }
    await parent.create(recursive: true);
  }

  String _relativePath(String absolutePath) {
    final relative = p.relative(absolutePath, from: _canonicalRoot);
    if (relative == '.') {
      return WorkspacePath.root;
    }
    return relative.split(p.separator).join('/');
  }

  /// Resolves [relativePath] to an absolute path after verifying that the
  /// nearest existing ancestor (which may be the target itself) does not
  /// escape the canonical root through a symlink.
  Future<String> _resolve(String relativePath) async {
    final normalized = WorkspacePath.normalize(relativePath);
    final candidate = normalized == WorkspacePath.root
        ? _canonicalRoot
        : p.join(_canonicalRoot, normalized);
    if (!WorkspacePath.isWithin(_canonicalRoot, candidate)) {
      throw UnsafeWorkspacePathException(
        relativePath,
        'resolved path escapes the workspace root',
      );
    }

    var probe = candidate;
    while (true) {
      final type = await FileSystemEntity.type(probe, followLinks: false);
      if (type != FileSystemEntityType.notFound) {
        final resolved = await File(probe).resolveSymbolicLinks();
        if (!WorkspacePath.isWithin(_canonicalRoot, resolved)) {
          throw UnsafeWorkspacePathException(
            relativePath,
            'symbolic link escapes the workspace root',
          );
        }
        break;
      }
      final parent = p.dirname(probe);
      if (parent == probe) {
        break;
      }
      probe = parent;
    }
    return candidate;
  }
}
