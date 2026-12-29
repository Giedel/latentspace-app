import 'dart:convert';

import 'fnv1a_checksum.dart';
import 'sandbox_file_system.dart';
import 'workspace_path.dart';

/// Thrown when a recorded filesystem action cannot be inspected or applied
/// safely.
class FilesystemActionException implements Exception {
  const FilesystemActionException(this.message);

  final String message;

  @override
  String toString() => 'FilesystemActionException: $message';
}

/// Kind of a workspace entry at one recorded path.
enum FilesystemEntryKind { missing, file, directory, symlink }

/// One recorded filesystem state: what a path was or is expected to be.
///
/// Equality compares [kind] and [checksum] only. [sizeBytes] is advisory
/// metadata used to bound reads, never a safety check.
class FilesystemEntryState {
  const FilesystemEntryState({
    required this.kind,
    this.checksum,
    this.sizeBytes,
  });

  const FilesystemEntryState.missing()
    : kind = FilesystemEntryKind.missing,
      checksum = null,
      sizeBytes = null;

  factory FilesystemEntryState.fromJson(Object? json) {
    if (json is! Map<String, Object?>) throw _invalid();
    const allowed = {'kind', 'checksum', 'sizeBytes'};
    if (!json.keys.every(allowed.contains)) throw _invalid();
    final rawKind = json['kind'];
    final kind = FilesystemEntryKind.values
        .where((candidate) => candidate.name == rawKind)
        .firstOrNull;
    if (kind == null) throw _invalid();
    final checksum = json['checksum'];
    final sizeBytes = json['sizeBytes'];
    if (sizeBytes != null && (sizeBytes is! int || sizeBytes < 0)) {
      throw _invalid();
    }
    switch (kind) {
      case FilesystemEntryKind.missing:
      case FilesystemEntryKind.directory:
        if (checksum != null || sizeBytes != null) throw _invalid();
      case FilesystemEntryKind.file:
      case FilesystemEntryKind.symlink:
        if (checksum is! String || checksum.isEmpty) throw _invalid();
    }
    return FilesystemEntryState(
      kind: kind,
      checksum: checksum as String?,
      sizeBytes: sizeBytes as int?,
    );
  }

  final FilesystemEntryKind kind;

  /// FNV-1a checksum of the file bytes or of the raw symlink target.
  final String? checksum;

  /// Advisory size in bytes, used to bound verification reads.
  final int? sizeBytes;

  bool get exists => kind != FilesystemEntryKind.missing;

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    if (checksum != null) 'checksum': checksum,
    if (sizeBytes != null) 'sizeBytes': sizeBytes,
  };

  @override
  bool operator ==(Object other) =>
      other is FilesystemEntryState &&
      other.kind == kind &&
      other.checksum == checksum;

  @override
  int get hashCode => Object.hash(kind, checksum);
}

/// Prior state of one path plus the snapshot that holds its bytes.
class FilesystemPriorPath {
  const FilesystemPriorPath({
    required this.path,
    required this.state,
    this.snapshotId,
  });

  factory FilesystemPriorPath.fromJson(Object? json) {
    if (json is! Map<String, Object?>) throw _invalid();
    const allowed = {'path', 'kind', 'checksum', 'sizeBytes', 'snapshotId'};
    if (!json.keys.every(allowed.contains)) throw _invalid();
    final path = _requireWorkspacePath(json['path']);
    final state = FilesystemEntryState.fromJson({
      'kind': json['kind'],
      if (json['checksum'] != null) 'checksum': json['checksum'],
      if (json['sizeBytes'] != null) 'sizeBytes': json['sizeBytes'],
    });
    final snapshotId = json['snapshotId'];
    if (state.exists) {
      if (snapshotId is! String || snapshotId.isEmpty) throw _invalid();
    } else if (snapshotId != null) {
      throw _invalid();
    }
    return FilesystemPriorPath(
      path: path,
      state: state,
      snapshotId: snapshotId as String?,
    );
  }

  final String path;
  final FilesystemEntryState state;
  final String? snapshotId;

  Map<String, Object?> toJson() => {
    'path': path,
    ...state.toJson(),
    if (snapshotId != null) 'snapshotId': snapshotId,
  };
}

/// Expected post-action state of one path.
class FilesystemExpectedPath {
  const FilesystemExpectedPath({required this.path, required this.state});

  factory FilesystemExpectedPath.fromJson(Object? json) {
    if (json is! Map<String, Object?>) throw _invalid();
    const allowed = {'path', 'kind', 'checksum', 'sizeBytes'};
    if (!json.keys.every(allowed.contains)) throw _invalid();
    return FilesystemExpectedPath(
      path: _requireWorkspacePath(json['path']),
      state: FilesystemEntryState.fromJson({
        'kind': json['kind'],
        if (json['checksum'] != null) 'checksum': json['checksum'],
        if (json['sizeBytes'] != null) 'sizeBytes': json['sizeBytes'],
      }),
    );
  }

  final String path;
  final FilesystemEntryState state;

  Map<String, Object?> toJson() => {'path': path, ...state.toJson()};
}

/// State recorded before a filesystem action, stored as
/// `prior_state_json`.
class FilesystemPriorManifest {
  FilesystemPriorManifest({
    required this.workspaceId,
    required List<FilesystemPriorPath> paths,
  }) : paths = List.unmodifiable(paths);

  static const int supportedVersion = 1;

  final String workspaceId;
  final List<FilesystemPriorPath> paths;

  String encode() => jsonEncode({
    'version': supportedVersion,
    'workspaceId': workspaceId,
    'paths': [for (final path in paths) path.toJson()],
  });

  static FilesystemPriorManifest decode(String source) {
    final json = _decodeObject(source, const {
      'version',
      'workspaceId',
      'paths',
    });
    final workspaceId = _requireWorkspaceId(json['workspaceId']);
    final rawPaths = _requirePaths(json['paths']);
    final seen = <String>{};
    final paths = <FilesystemPriorPath>[];
    for (final raw in rawPaths) {
      final entry = FilesystemPriorPath.fromJson(raw);
      if (!seen.add(entry.path)) throw _invalid();
      paths.add(entry);
    }
    return FilesystemPriorManifest(workspaceId: workspaceId, paths: paths);
  }
}

/// State expected after a filesystem action, stored as
/// `expected_state_json`.
class FilesystemExpectedManifest {
  FilesystemExpectedManifest({
    required this.workspaceId,
    required List<FilesystemExpectedPath> paths,
  }) : paths = List.unmodifiable(paths);

  static const int supportedVersion = 1;

  final String workspaceId;
  final List<FilesystemExpectedPath> paths;

  String encode() => jsonEncode({
    'version': supportedVersion,
    'workspaceId': workspaceId,
    'paths': [for (final path in paths) path.toJson()],
  });

  static FilesystemExpectedManifest decode(String source) {
    final json = _decodeObject(source, const {
      'version',
      'workspaceId',
      'paths',
    });
    final workspaceId = _requireWorkspaceId(json['workspaceId']);
    final rawPaths = _requirePaths(json['paths']);
    final seen = <String>{};
    final paths = <FilesystemExpectedPath>[];
    for (final raw in rawPaths) {
      final entry = FilesystemExpectedPath.fromJson(raw);
      if (!seen.add(entry.path)) throw _invalid();
      paths.add(entry);
    }
    return FilesystemExpectedManifest(workspaceId: workspaceId, paths: paths);
  }
}

/// Validated pair of manifests read from one journal entry.
///
/// Parsing is strict and defensive: journal data is decoded again at reversal
/// time and never trusted just because it was written earlier.
class FilesystemActionManifest {
  const FilesystemActionManifest._({
    required this.action,
    required this.targetPath,
    required this.workspaceId,
    required this.prior,
    required this.expected,
  });

  static const String domainName = 'filesystem';
  static const Set<String> supportedActions = {
    'write',
    'edit',
    'move',
    'copy',
    'mkdir',
    'delete',
  };

  final String action;
  final String targetPath;
  final String workspaceId;
  final FilesystemPriorManifest prior;
  final FilesystemExpectedManifest expected;

  /// Returns a validated manifest pair, or null when anything is inconsistent.
  static FilesystemActionManifest? tryParse({
    required String domain,
    required String action,
    required String targetId,
    required String? priorStateJson,
    required String expectedStateJson,
    required String workspaceId,
  }) {
    if (domain != domainName || !supportedActions.contains(action)) {
      return null;
    }
    if (priorStateJson == null || targetId.isEmpty) return null;
    final FilesystemPriorManifest prior;
    final FilesystemExpectedManifest expected;
    try {
      prior = FilesystemPriorManifest.decode(priorStateJson);
      expected = FilesystemExpectedManifest.decode(expectedStateJson);
    } on FormatException {
      return null;
    }
    if (prior.workspaceId != workspaceId ||
        expected.workspaceId != workspaceId) {
      return null;
    }
    final String normalizedTarget;
    try {
      normalizedTarget = WorkspacePath.normalize(targetId);
    } on UnsafeWorkspacePathException {
      return null;
    }
    if (normalizedTarget != targetId) return null;
    final priorPaths = prior.paths.map((entry) => entry.path).toSet();
    final expectedPaths = expected.paths.map((entry) => entry.path).toSet();
    if (priorPaths.length != expectedPaths.length ||
        !priorPaths.containsAll(expectedPaths) ||
        !priorPaths.contains(normalizedTarget)) {
      return null;
    }
    return FilesystemActionManifest._(
      action: action,
      targetPath: normalizedTarget,
      workspaceId: workspaceId,
      prior: prior,
      expected: expected,
    );
  }

  FilesystemPriorPath? priorFor(String path) {
    for (final entry in prior.paths) {
      if (entry.path == path) return entry;
    }
    return null;
  }

  FilesystemExpectedPath? expectedFor(String path) {
    for (final entry in expected.paths) {
      if (entry.path == path) return entry;
    }
    return null;
  }
}

/// Reads the current state of a workspace path for verification.
///
/// Symbolic links are reported as links without following them. Files larger
/// than [maxBytes] throw instead of being loaded into memory.
class FilesystemStateProbe {
  const FilesystemStateProbe(
    this.fileSystem, {
    this.maxBytes = 5 * 1024 * 1024,
  });

  final SandboxFileSystem fileSystem;
  final int maxBytes;

  Future<FilesystemEntryState> read(String path) async {
    final normalized = WorkspacePath.normalize(path);
    if (!await fileSystem.exists(normalized)) {
      return const FilesystemEntryState.missing();
    }
    final entry = await fileSystem.stat(normalized);
    if (entry.isDirectory) {
      return const FilesystemEntryState(kind: FilesystemEntryKind.directory);
    }
    if (entry.isSymlink) {
      final target = await fileSystem.readSymlink(normalized);
      final bytes = utf8.encode(target);
      return FilesystemEntryState(
        kind: FilesystemEntryKind.symlink,
        checksum: Fnv1aChecksum.ofBytes(bytes),
        sizeBytes: bytes.length,
      );
    }
    final bytes = await fileSystem.readBytes(normalized, maxBytes: maxBytes);
    return FilesystemEntryState(
      kind: FilesystemEntryKind.file,
      checksum: Fnv1aChecksum.ofBytes(bytes),
      sizeBytes: bytes.length,
    );
  }
}

FormatException _invalid() => const FormatException('Invalid filesystem state');

Map<String, Object?> _decodeObject(String source, Set<String> allowedKeys) {
  final Object? decoded;
  try {
    decoded = jsonDecode(source);
  } on FormatException {
    throw _invalid();
  }
  if (decoded is! Map<String, Object?>) throw _invalid();
  if (!decoded.keys.every(allowedKeys.contains)) throw _invalid();
  if (decoded['version'] != 1) throw _invalid();
  return decoded;
}

String _requireWorkspaceId(Object? raw) {
  if (raw is! String || raw.isEmpty) throw _invalid();
  return raw;
}

List<Object?> _requirePaths(Object? raw) {
  if (raw is! List || raw.isEmpty) throw _invalid();
  return raw;
}

String _requireWorkspacePath(Object? raw) {
  if (raw is! String || raw.isEmpty) throw _invalid();
  final String normalized;
  try {
    normalized = WorkspacePath.normalize(raw);
  } on UnsafeWorkspacePathException {
    throw _invalid();
  }
  if (normalized != raw || normalized == WorkspacePath.root) throw _invalid();
  return raw;
}
