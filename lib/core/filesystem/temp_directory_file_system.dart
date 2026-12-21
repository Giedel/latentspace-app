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
  ///
  /// When [expectedCanonicalRoot] is supplied, the root must resolve to it;
  /// an existing symlink or non-directory root is rejected before creation.
  static Future<TempDirectoryFileSystem> open(
    Directory root, {
    String? expectedCanonicalRoot,
  }) async {
    final beforeType = await FileSystemEntity.type(
      root.path,
      followLinks: false,
    );
    if (beforeType != FileSystemEntityType.notFound &&
        beforeType != FileSystemEntityType.directory) {
      throw SandboxFileSystemException(
        'Workspace root must be a real directory: ${root.path}',
      );
    }
    await root.create(recursive: true);
    final type = await FileSystemEntity.type(root.path, followLinks: false);
    if (type != FileSystemEntityType.directory) {
      throw SandboxFileSystemException(
        'Workspace root must be a real directory: ${root.path}',
      );
    }
    final canonicalRoot = await root.resolveSymbolicLinks();
    if (expectedCanonicalRoot != null &&
        !p.equals(canonicalRoot, expectedCanonicalRoot)) {
      throw SandboxFileSystemException(
        'Workspace root does not match the approved location',
      );
    }
    return TempDirectoryFileSystem._(root, canonicalRoot);
  }

  String get rootPath => _root.path;

  /// Canonical root pinned when this filesystem was opened.
  String get canonicalRoot => _canonicalRoot;

  @override
  Future<bool> exists(String relativePath) async {
    final candidate = await _resolve(relativePath, followFinalLink: false);
    final type = await FileSystemEntity.type(candidate, followLinks: false);
    return type != FileSystemEntityType.notFound;
  }

  @override
  Future<FileSystemEntry> stat(String relativePath) async {
    final normalized = WorkspacePath.normalize(relativePath);
    final candidate = await _resolve(normalized, followFinalLink: false);
    final type = await FileSystemEntity.type(candidate, followLinks: false);
    if (type == FileSystemEntityType.notFound) {
      throw SandboxFileSystemException('Path not found: $normalized');
    }
    if (type == FileSystemEntityType.link) {
      return _symlinkEntry(normalized, candidate);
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
    final candidate = await _resolve(normalized, followFinalLink: true);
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
          await _symlinkEntry(_relativePath(entity.path), entity.path),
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
    final candidate = await _resolve(normalized, followFinalLink: true);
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
    final candidate = await _resolve(normalized, followFinalLink: false);
    final type = await FileSystemEntity.type(candidate, followLinks: false);
    if (type == FileSystemEntityType.link) {
      throw SandboxFileSystemException(
        'Refusing to write through a symbolic link: $normalized',
      );
    }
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
    final candidate = await _resolve(normalized, followFinalLink: false);
    final type = await FileSystemEntity.type(candidate, followLinks: false);
    if (type == FileSystemEntityType.link) {
      throw SandboxFileSystemException(
        'Refusing to create a directory over a symbolic link: $normalized',
      );
    }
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
    final candidate = await _resolve(normalized, followFinalLink: false);
    final type = await FileSystemEntity.type(candidate, followLinks: false);
    if (type != FileSystemEntityType.notFound) {
      throw SandboxFileSystemException('A path already exists at: $normalized');
    }
    await Link(candidate).create(target);
  }

  @override
  Future<String> readSymlink(String relativePath) async {
    final normalized = WorkspacePath.normalize(relativePath);
    final candidate = await _resolve(normalized, followFinalLink: false);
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
    final sourceCandidate = await _resolve(source, followFinalLink: false);
    final destinationCandidate = await _resolve(
      destination,
      followFinalLink: false,
    );
    final sourceType = await FileSystemEntity.type(
      sourceCandidate,
      followLinks: false,
    );
    if (sourceType == FileSystemEntityType.notFound) {
      throw SandboxFileSystemException('Source not found: $source');
    }

    final destinationType = await FileSystemEntity.type(
      destinationCandidate,
      followLinks: false,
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
      if (destinationType == FileSystemEntityType.link) {
        await Link(destinationCandidate).delete();
      } else {
        await File(destinationCandidate).delete();
      }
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
    final sourceCandidate = await _resolve(source, followFinalLink: false);
    final destinationCandidate = await _resolve(
      destination,
      followFinalLink: false,
    );
    final sourceType = await FileSystemEntity.type(
      sourceCandidate,
      followLinks: false,
    );
    if (sourceType == FileSystemEntityType.link) {
      throw SandboxFileSystemException(
        'Refusing to copy a symbolic link: $source',
      );
    }
    if (sourceType != FileSystemEntityType.file) {
      throw SandboxFileSystemException('Only files can be copied: $source');
    }
    final destinationType = await FileSystemEntity.type(
      destinationCandidate,
      followLinks: false,
    );
    if (destinationType == FileSystemEntityType.link) {
      throw SandboxFileSystemException(
        'Refusing to copy through a symbolic link: $destination',
      );
    }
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
    final candidate = await _resolve(normalized, followFinalLink: false);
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

  /// Resolves [relativePath] to an absolute path inside the workspace.
  ///
  /// The parent chain is always verified first, so no operation can traverse
  /// a symlink that escapes the canonical root or a broken one that cannot be
  /// resolved.
  ///
  /// When [followFinalLink] is true the final component is verified as well:
  /// reading through a broken link or a link that escapes the root throws
  /// instead of being followed. Mutation methods pass false and reject a
  /// symlink final component themselves, so a write never lands on a link's
  /// target.
  Future<String> _resolve(
    String relativePath, {
    required bool followFinalLink,
  }) async {
    final normalized = WorkspacePath.normalize(relativePath);
    if (normalized == WorkspacePath.root) {
      return _canonicalRoot;
    }
    final candidate = p.join(_canonicalRoot, normalized);
    if (!WorkspacePath.isWithin(_canonicalRoot, candidate)) {
      throw UnsafeWorkspacePathException(
        relativePath,
        'resolved path escapes the workspace root',
      );
    }
    await _verifyContained(p.dirname(candidate), relativePath);
    if (!followFinalLink) {
      return candidate;
    }
    final type = await FileSystemEntity.type(candidate, followLinks: false);
    if (type == FileSystemEntityType.link) {
      final resolved = await _tryResolve(candidate);
      if (resolved == null) {
        throw SandboxFileSystemException('Broken symbolic link: $normalized');
      }
      if (!WorkspacePath.isWithin(_canonicalRoot, resolved)) {
        throw UnsafeWorkspacePathException(
          relativePath,
          'symbolic link escapes the workspace root',
        );
      }
    }
    return candidate;
  }

  /// Verifies that [path] and every link between the workspace root and it
  /// resolve inside the canonical root.
  ///
  /// Walks up from [path] to the nearest existing ancestor because
  /// intermediate components may not exist yet.
  Future<void> _verifyContained(String path, String rawPath) async {
    var probe = path;
    while (true) {
      final type = await FileSystemEntity.type(probe, followLinks: false);
      if (type != FileSystemEntityType.notFound) {
        final resolved = await _tryResolve(probe);
        if (resolved == null) {
          throw SandboxFileSystemException(
            type == FileSystemEntityType.link
                ? 'Broken symbolic link in path: $rawPath'
                : 'Cannot resolve path: $rawPath',
          );
        }
        if (!WorkspacePath.isWithin(_canonicalRoot, resolved)) {
          throw UnsafeWorkspacePathException(
            rawPath,
            'symbolic link escapes the workspace root',
          );
        }
        return;
      }
      final parent = p.dirname(probe);
      if (parent == probe) {
        return;
      }
      probe = parent;
    }
  }

  /// Returns the fully resolved path, or null when [path] cannot be resolved
  /// (for example a broken symbolic link).
  Future<String?> _tryResolve(String path) async {
    try {
      return await File(path).resolveSymbolicLinks();
    } on FileSystemException {
      return null;
    }
  }

  /// Builds an entry for the symbolic link at [candidate].
  ///
  /// Size and modification time come from the link target only when that
  /// target stays inside the workspace. Broken links and links that escape
  /// the root fall back to zero size and the current time instead of leaking
  /// or fabricating target metadata.
  Future<FileSystemEntry> _symlinkEntry(
    String relativePath,
    String candidate,
  ) async {
    var sizeBytes = 0;
    var modifiedAt = DateTime.now();
    final target = await _linkTarget(candidate);
    if (target.isNotEmpty) {
      final lexicalTarget = p.isAbsolute(target)
          ? p.normalize(target)
          : p.normalize(p.join(p.dirname(candidate), target));
      if (WorkspacePath.isWithin(_canonicalRoot, lexicalTarget)) {
        final resolved = await _tryResolve(candidate);
        if (resolved != null &&
            WorkspacePath.isWithin(_canonicalRoot, resolved)) {
          try {
            final targetStat = await File(resolved).stat();
            sizeBytes = targetStat.size;
            modifiedAt = targetStat.modified;
          } on FileSystemException {
            // Keep the fallback metadata when the target disappears.
          }
        }
      }
    }
    return FileSystemEntry(
      relativePath: relativePath,
      name: p.basename(candidate),
      type: FileSystemEntryType.symlink,
      sizeBytes: sizeBytes,
      modifiedAt: modifiedAt,
    );
  }

  Future<String> _linkTarget(String candidate) async {
    try {
      return await Link(candidate).target();
    } on FileSystemException {
      return '';
    }
  }
}
