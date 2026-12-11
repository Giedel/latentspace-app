import 'package:path/path.dart' as p;

/// Thrown when a caller supplies a path that is not a safe workspace-relative
/// path (absolute paths, parent traversal, Windows separators, null bytes).
class UnsafeWorkspacePathException implements Exception {
  const UnsafeWorkspacePathException(this.rawPath, this.reason);

  final String rawPath;
  final String reason;

  @override
  String toString() => 'Unsafe workspace path "$rawPath": $reason';
}

/// Normalizes and validates paths that are relative to a workspace root.
///
/// This is backend-independent. Both the temporary-directory backend and a
/// future Android SAF backend use the same rules before touching storage.
abstract final class WorkspacePath {
  static const root = '.';

  /// Returns a normalized relative path or throws
  /// [UnsafeWorkspacePathException].
  ///
  /// The workspace root is returned as [root] (`.`).
  static String normalize(String rawPath) {
    if (rawPath.contains('\u0000')) {
      throw UnsafeWorkspacePathException(rawPath, 'contains a null byte');
    }
    if (rawPath.contains('\\')) {
      throw UnsafeWorkspacePathException(
        rawPath,
        'backslashes are not allowed; use forward slashes',
      );
    }
    if (rawPath.isEmpty) {
      return root;
    }
    if (p.posix.isAbsolute(rawPath) ||
        RegExp(r'^[A-Za-z]:').hasMatch(rawPath)) {
      throw UnsafeWorkspacePathException(
        rawPath,
        'absolute paths are not allowed',
      );
    }

    final normalized = p.posix.normalize(rawPath);
    if (normalized == '..' ||
        normalized.startsWith('../') ||
        p.posix.isAbsolute(normalized)) {
      throw UnsafeWorkspacePathException(
        rawPath,
        'path escapes the workspace root',
      );
    }
    return normalized;
  }

  static String join(String parent, String child) {
    final normalizedParent = normalize(parent);
    final normalizedChild = normalize(child);
    if (normalizedParent == root) {
      return normalizedChild;
    }
    if (normalizedChild == root) {
      return normalizedParent;
    }
    return normalize(p.posix.join(normalizedParent, normalizedChild));
  }

  /// Whether [candidate] is the root or is contained by [root].
  static bool isWithin(String rootPath, String candidatePath) {
    return p.equals(rootPath, candidatePath) ||
        p.isWithin(rootPath, candidatePath);
  }
}
