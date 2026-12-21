import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/services/agent_workspace_providers.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory parent;

  setUp(() async {
    parent = await Directory.systemTemp.createTemp('snapshot_root_provider_');
    addTearDown(() async {
      if (await parent.exists()) await parent.delete(recursive: true);
    });
  });

  ProviderContainer containerFor(Directory base) {
    final container = ProviderContainer(
      overrides: [
        agentWorkspaceBaseDirectoryProvider.overrideWith((ref) async => base),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('confirms a real parent and pins the canonical snapshot root', () async {
    final base = Directory(p.join(parent.path, 'agent_workspace'))
      ..createSync();
    final container = containerFor(base);

    final location = await container.read(snapshotStorageRootProvider.future);

    expect(location.isConfirmable, isTrue);
    expect(location.directory.path, p.join(base.path, 'snapshots'));
    expect(
      location.canonicalPath,
      p.join(await base.resolveSymbolicLinks(), 'snapshots'),
    );
  });

  test('does not create the workspace or snapshot directories', () async {
    final base = Directory(p.join(parent.path, 'agent_workspace'))
      ..createSync();
    final container = containerFor(base);
    final before =
        parent.listSync(recursive: true).map((entity) => entity.path).toList()
          ..sort();

    await container.read(snapshotStorageRootProvider.future);

    final after =
        parent.listSync(recursive: true).map((entity) => entity.path).toList()
          ..sort();
    expect(after, before);
    expect(Directory(p.join(base.path, 'snapshots')).existsSync(), isFalse);
  });

  test(
    'a missing parent is allowed and resolves to the expected path',
    () async {
      final base = Directory(p.join(parent.path, 'agent_workspace'));
      final container = containerFor(base);

      final location = await container.read(snapshotStorageRootProvider.future);

      expect(location.isConfirmable, isTrue);
      expect(
        location.canonicalPath,
        p.join(
          await parent.resolveSymbolicLinks(),
          'agent_workspace',
          'snapshots',
        ),
      );
      expect(base.existsSync(), isFalse);
    },
  );

  test('a symlinked parent is never confirmed', () async {
    final target = Directory(p.join(parent.path, 'target'))..createSync();
    final base = Directory(p.join(parent.path, 'agent_workspace'));
    try {
      Link(base.path).createSync(target.path);
    } on FileSystemException {
      return;
    }
    final container = containerFor(base);

    final location = await container.read(snapshotStorageRootProvider.future);

    expect(location.isConfirmable, isFalse);
    expect(location.canonicalPath, isNull);
  });

  test('a non-directory parent is never confirmed', () async {
    final file = File(p.join(parent.path, 'agent_workspace'))
      ..writeAsStringSync('x');
    final container = containerFor(Directory(file.path));

    final location = await container.read(snapshotStorageRootProvider.future);

    expect(location.isConfirmable, isFalse);
  });

  test('the pinned root does not change when the parent is replaced', () async {
    final base = Directory(p.join(parent.path, 'agent_workspace'))
      ..createSync();
    final container = containerFor(base);
    final first = await container.read(snapshotStorageRootProvider.future);

    await base.rename(p.join(parent.path, 'moved'));
    final outside = Directory(p.join(parent.path, 'outside'))..createSync();
    try {
      Link(base.path).createSync(outside.path);
    } on FileSystemException {
      return;
    }

    final second = await container.read(snapshotStorageRootProvider.future);

    expect(second.canonicalPath, first.canonicalPath);
    expect(second.isConfirmable, isTrue);
  });
}
