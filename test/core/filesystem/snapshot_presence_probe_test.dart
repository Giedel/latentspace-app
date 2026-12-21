import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/filesystem/snapshot_presence_probe.dart';
import 'package:latentspace/core/filesystem/snapshot_storage.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;
  late Directory outside;
  late String canonical;

  setUp(() async {
    final parent = await Directory.systemTemp.createTemp('snapshot_probe_');
    root = Directory(p.join(parent.path, 'snapshots'))..createSync();
    outside = Directory(p.join(parent.path, 'outside'))..createSync();
    canonical = await root.resolveSymbolicLinks();
    addTearDown(() async {
      if (await parent.exists()) await parent.delete(recursive: true);
    });
  });

  FileSnapshotPresenceProbe probe() {
    return FileSnapshotPresenceProbe(
      location: SnapshotStorageRoot(directory: root, canonicalPath: canonical),
    );
  }

  List<String> listing(Directory directory) {
    if (!directory.existsSync()) return const [];
    return directory
        .listSync(recursive: true, followLinks: false)
        .map((entity) => entity.path)
        .toList()
      ..sort();
  }

  test('reports an existing snapshot as present', () async {
    final file = File(p.join(root.path, 'snapshot-1'))
      ..writeAsStringSync('bytes');

    expect(await probe().check(file.path), SnapshotPresence.present);
  });

  test('reports a missing snapshot inside the root as missing', () async {
    expect(
      await probe().check(p.join(root.path, 'missing-snapshot')),
      SnapshotPresence.missing,
    );
  });

  test('rejects a path outside the approved root', () async {
    final file = File(p.join(outside.path, 'snapshot-1'))
      ..writeAsStringSync('bytes');

    expect(await probe().check(file.path), SnapshotPresence.unknown);
  });

  test('rejects path traversal out of the root', () async {
    final file = File(p.join(outside.path, 'snapshot-1'))
      ..writeAsStringSync('bytes');
    final traversal = p.join(root.path, '..', 'outside', 'snapshot-1');

    expect(await probe().check(traversal), SnapshotPresence.unknown);
    expect(file.existsSync(), isTrue);
  });

  test('rejects a symbolic-link escape', () async {
    final secret = File(p.join(outside.path, 'secret'))..writeAsStringSync('x');
    try {
      Link(p.join(root.path, 'escape')).createSync(outside.path);
    } on FileSystemException {
      // Symlink creation may be unsupported on some platforms.
      return;
    }

    expect(
      await probe().check(p.join(root.path, 'escape', 'secret')),
      SnapshotPresence.unknown,
    );
    expect(secret.existsSync(), isTrue);
  });

  test('reports a broken symbolic link as unknown', () async {
    try {
      Link(p.join(root.path, 'broken'))
          .createSync(p.join(root.path, 'does-not-exist'));
    } on FileSystemException {
      return;
    }

    expect(
      await probe().check(p.join(root.path, 'broken')),
      SnapshotPresence.unknown,
    );
  });

  test('reports an invalid path as unknown', () async {
    final file = File(p.join(root.path, 'a.txt'))..writeAsStringSync('x');

    expect(
      await probe().check(p.join(file.path, 'child')),
      SnapshotPresence.unknown,
    );
    expect(
      await probe().check('${root.path}/\u0000bad'),
      SnapshotPresence.unknown,
    );
  });

  test('reports unknown when the approved root does not exist', () async {
    await root.delete(recursive: true);

    expect(
      await probe().check(p.join(root.path, 'snapshot-1')),
      SnapshotPresence.unknown,
    );
  });

  test('the unavailable probe always reports unknown', () async {
    const unavailable = UnknownSnapshotPresenceProbe();

    expect(await unavailable.check('/any/path'), SnapshotPresence.unknown);
  });

  test('an unconfirmed root reports unknown', () async {
    expect(
      await FileSnapshotPresenceProbe(
        location: SnapshotStorageRoot(directory: root),
      ).check(p.join(root.path, 'snapshot-1')),
      SnapshotPresence.unknown,
    );
  });

  test('parent replacement never makes the probe trust a new root', () async {
    final parent = await Directory.systemTemp.createTemp('snapshot_parent_');
    addTearDown(() async {
      if (await parent.exists()) await parent.delete(recursive: true);
    });
    final approved = Directory(p.join(parent.path, 'agent_workspace'))
      ..createSync();
    final rootDir = Directory(p.join(approved.path, 'snapshots'))..createSync();
    final outsideParent = Directory(p.join(parent.path, 'outside'))
      ..createSync();
    final outsideSnapshots = Directory(p.join(outsideParent.path, 'snapshots'))
      ..createSync();
    File(p.join(outsideSnapshots.path, 'snapshot-1'))
        .writeAsStringSync('outside');

    final storage = await DirectorySnapshotStorage.open(rootDir);
    final pinned = SnapshotStorageRoot(
      directory: rootDir,
      canonicalPath: storage.canonicalRoot,
    );
    final locator = p.join(rootDir.path, 'snapshot-1');

    await approved.delete(recursive: true);
    try {
      Link(approved.path).createSync(outsideParent.path);
    } on FileSystemException {
      return;
    }

    expect(
      await FileSnapshotPresenceProbe(location: pinned).check(locator),
      SnapshotPresence.unknown,
      reason: 'The pinned root must never be replaced by the swapped parent',
    );
    await expectLater(
      storage.exists(locator),
      throwsA(isA<SnapshotStorageException>()),
    );
  });

  test(
    'rejects a root replaced by a symlink to an outside directory',
    () async {
      File(p.join(outside.path, 'snapshot-1')).writeAsStringSync('bytes');
      await root.delete(recursive: true);
      try {
        Link(root.path).createSync(outside.path);
      } on FileSystemException {
        return;
      }

      expect(
        await probe().check(p.join(root.path, 'snapshot-1')),
        SnapshotPresence.unknown,
      );
    },
  );

  test('rejects a root symlink when the requested file is absent', () async {
    Directory(p.join(outside.path, 'nested')).createSync();
    await root.delete(recursive: true);
    try {
      Link(root.path).createSync(outside.path);
    } on FileSystemException {
      return;
    }

    expect(
      await probe().check(p.join(root.path, 'nested', 'missing.txt')),
      SnapshotPresence.unknown,
    );
  });

  test('reports a broken root as unknown', () async {
    await root.delete(recursive: true);
    try {
      Link(root.path).createSync(p.join(root.parent.path, 'absent'));
    } on FileSystemException {
      return;
    }

    expect(
      await probe().check(p.join(root.path, 'snapshot-1')),
      SnapshotPresence.unknown,
    );
  });

  test('checks never change files or directories', () async {
    File(p.join(root.path, 'snapshot-1')).writeAsStringSync('bytes');
    File(p.join(outside.path, 'other')).writeAsStringSync('other');
    final rootBefore = listing(root);
    final outsideBefore = listing(outside);

    await probe().check(p.join(root.path, 'snapshot-1'));
    await probe().check(p.join(root.path, 'missing'));
    await probe().check(p.join(outside.path, 'other'));
    await probe().check(p.join(root.path, '..', 'outside', 'other'));

    expect(listing(root), rootBefore);
    expect(listing(outside), outsideBefore);
  });
}
