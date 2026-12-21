import 'dart:io';

import 'package:path/path.dart' as p;

import 'snapshot_storage.dart';

/// Result of checking one recorded snapshot locator.
enum SnapshotPresence {
  /// The snapshot file exists inside the approved storage root.
  present,

  /// The snapshot file is absent and the containing directory is readable.
  missing,

  /// Availability or path safety could not be confirmed.
  ///
  /// This is never proof that the snapshot can be discarded.
  unknown,
}

/// Read-only check of whether a recorded snapshot file is available.
abstract interface class SnapshotPresenceProbe {
  Future<SnapshotPresence> check(String locator);
}

/// Probe used when the approved snapshot storage root is unavailable.
class UnknownSnapshotPresenceProbe implements SnapshotPresenceProbe {
  const UnknownSnapshotPresenceProbe();

  @override
  Future<SnapshotPresence> check(String locator) async =>
      SnapshotPresence.unknown;
}

/// Checks snapshot files only inside the approved pinned snapshot root.
///
/// It never creates, changes, or deletes anything. A locator outside the root,
/// a path that escapes through `..` or a symbolic link, or any invalid or
/// unreadable path returns [SnapshotPresence.unknown]. A `missing` or
/// `unknown` result never authorizes discarding data.
///
/// Containment and symbolic-link resolution happen before the existence
/// check. They reduce risk but cannot eliminate every race: Dart's path-based
/// filesystem API has no atomic check-and-use guarantee, so a path can change
/// between the check and the existence test. Whenever safety cannot be
/// confirmed the result is [SnapshotPresence.unknown]; this probe does not
/// claim to prevent every possible symbolic-link race.
class FileSnapshotPresenceProbe implements SnapshotPresenceProbe {
  FileSnapshotPresenceProbe({required SnapshotStorageRoot location})
    : _location = location; // ignore: prefer_initializing_formals

  final SnapshotStorageRoot _location;

  @override
  Future<SnapshotPresence> check(String locator) async {
    try {
      final canonicalPath = _location.canonicalPath;
      if (canonicalPath == null) return SnapshotPresence.unknown;
      final root = _location.directory;

      // The root itself must be a real directory. A symbolic link (even one
      // pointing at the expected place) is never trusted.
      final rootType = await FileSystemEntity.type(
        root.path,
        followLinks: false,
      );
      if (rootType != FileSystemEntityType.directory) {
        return SnapshotPresence.unknown;
      }
      final resolvedRoot = await root.resolveSymbolicLinks();
      if (!p.equals(resolvedRoot, canonicalPath)) {
        return SnapshotPresence.unknown;
      }

      final rootPath = p.normalize(root.absolute.path);
      if (!p.isAbsolute(locator)) return SnapshotPresence.unknown;
      if (RegExp(r'[\u0000-\u001F\u007F]').hasMatch(locator)) {
        return SnapshotPresence.unknown;
      }

      final normalized = p.normalize(locator);
      // Accept locators recorded under either the configured path or its
      // canonical form (snapshot storage records canonical paths). The
      // resolved-ancestor check below remains the security gate.
      if (!p.isWithin(rootPath, normalized) &&
          !p.isWithin(resolvedRoot, normalized)) {
        return SnapshotPresence.unknown;
      }

      // Containment must hold for the resolved path too, so a symbolic link
      // cannot redirect a read outside the root.
      final ancestor = await _nearestExistingAncestor(normalized);
      if (ancestor == null) return SnapshotPresence.unknown;
      final resolvedAncestor = await File(ancestor).resolveSymbolicLinks();
      if (!p.equals(resolvedRoot, resolvedAncestor) &&
          !p.isWithin(resolvedRoot, resolvedAncestor)) {
        return SnapshotPresence.unknown;
      }

      final file = File(normalized);
      if (await file.exists()) return SnapshotPresence.present;

      // `File.exists` can return false for permission errors, so the parent
      // directory is checked before reporting a genuine absence.
      final parent = file.parent;
      final parentType = await FileSystemEntity.type(
        parent.path,
        followLinks: false,
      );
      if (parentType == FileSystemEntityType.notFound) {
        return SnapshotPresence.missing;
      }
      if (parentType != FileSystemEntityType.directory) {
        return SnapshotPresence.unknown;
      }
      try {
        await parent.list(followLinks: false).take(1).toList();
      } catch (_) {
        return SnapshotPresence.unknown;
      }
      return SnapshotPresence.missing;
    } catch (_) {
      return SnapshotPresence.unknown;
    }
  }

  /// Nearest existing path at or above [path], without following links.
  Future<String?> _nearestExistingAncestor(String path) async {
    var probe = path;
    while (true) {
      final type = await FileSystemEntity.type(probe, followLinks: false);
      if (type != FileSystemEntityType.notFound) return probe;
      final parent = p.dirname(probe);
      if (parent == probe) return null;
      probe = parent;
    }
  }
}
