/// Type of a workspace entry.
enum FileSystemEntryType { file, directory, symlink }

/// A single file or directory inside a workspace.
///
/// [relativePath] is always normalized to use `/` separators and is relative
/// to the workspace root. The root itself is represented by `.`.
class FileSystemEntry {
  const FileSystemEntry({
    required this.relativePath,
    required this.name,
    required this.type,
    required this.sizeBytes,
    required this.modifiedAt,
  });

  final String relativePath;
  final String name;
  final FileSystemEntryType type;
  final int sizeBytes;
  final DateTime modifiedAt;

  bool get isFile => type == FileSystemEntryType.file;
  bool get isDirectory => type == FileSystemEntryType.directory;
  bool get isSymlink => type == FileSystemEntryType.symlink;

  Map<String, Object?> toJson() => {
    'path': relativePath,
    'name': name,
    'type': type.name,
    'size_bytes': sizeBytes,
    'modified_at': modifiedAt.toUtc().toIso8601String(),
  };
}
