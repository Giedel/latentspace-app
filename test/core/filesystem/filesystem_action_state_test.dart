import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/filesystem/filesystem_action_state.dart';
import 'package:latentspace/core/filesystem/temp_directory_file_system.dart';

void main() {
  group('FilesystemEntryState', () {
    test('round-trips each kind', () {
      final states = [
        const FilesystemEntryState.missing(),
        const FilesystemEntryState(kind: FilesystemEntryKind.directory),
        const FilesystemEntryState(
          kind: FilesystemEntryKind.file,
          checksum: '0123456789abcdef',
          sizeBytes: 3,
        ),
        const FilesystemEntryState(
          kind: FilesystemEntryKind.symlink,
          checksum: 'fedcba9876543210',
        ),
      ];
      for (final state in states) {
        expect(FilesystemEntryState.fromJson(state.toJson()), state);
      }
    });

    test('rejects malformed states', () {
      final invalid = <Object?>[
        null,
        'file',
        {'kind': 'unknown'},
        {'kind': 'file'},
        {'kind': 'directory', 'checksum': '0123456789abcdef'},
        {'kind': 'missing', 'checksum': '0123456789abcdef'},
        {'kind': 'file', 'checksum': '0123456789abcdef', 'sizeBytes': -1},
        {'kind': 'file', 'checksum': '0123456789abcdef', 'extra': 1},
      ];
      for (final json in invalid) {
        expect(
          () => FilesystemEntryState.fromJson(json),
          throwsFormatException,
          reason: '$json',
        );
      }
    });
  });

  group('manifests', () {
    FilesystemPriorManifest prior() => FilesystemPriorManifest(
      workspaceId: 'workspace-1',
      paths: const [
        FilesystemPriorPath(
          path: 'notes/a.txt',
          state: FilesystemEntryState(
            kind: FilesystemEntryKind.file,
            checksum: '0123456789abcdef',
          ),
          snapshotId: 'snapshot-1',
        ),
        FilesystemPriorPath(
          path: 'notes/b.txt',
          state: FilesystemEntryState.missing(),
        ),
      ],
    );

    FilesystemExpectedManifest expected() => FilesystemExpectedManifest(
      workspaceId: 'workspace-1',
      paths: const [
        FilesystemExpectedPath(
          path: 'notes/a.txt',
          state: FilesystemEntryState(
            kind: FilesystemEntryKind.file,
            checksum: 'fedcba9876543210',
          ),
        ),
        FilesystemExpectedPath(
          path: 'notes/b.txt',
          state: FilesystemEntryState(
            kind: FilesystemEntryKind.file,
            checksum: '1111111111111111',
          ),
        ),
      ],
    );

    test('round-trip', () {
      expect(
        FilesystemPriorManifest.decode(prior().encode()).encode(),
        prior().encode(),
      );
      expect(
        FilesystemExpectedManifest.decode(expected().encode()).encode(),
        expected().encode(),
      );
    });

    test('rejects invalid prior manifests', () {
      final cases = <String>[
        'not json',
        jsonEncode({'version': 2, 'workspaceId': 'w', 'paths': []}),
        jsonEncode({'version': 1, 'workspaceId': '', 'paths': []}),
        jsonEncode({'version': 1, 'workspaceId': 'w', 'paths': []}),
        jsonEncode({
          'version': 1,
          'workspaceId': 'w',
          'paths': [
            {'path': 'a/../b', 'kind': 'missing'},
          ],
        }),
        jsonEncode({
          'version': 1,
          'workspaceId': 'w',
          'paths': [
            {'path': '/absolute', 'kind': 'missing'},
          ],
        }),
        jsonEncode({
          'version': 1,
          'workspaceId': 'w',
          'paths': [
            {'path': 'a', 'kind': 'missing'},
            {'path': 'a', 'kind': 'missing'},
          ],
        }),
        jsonEncode({
          'version': 1,
          'workspaceId': 'w',
          'paths': [
            {'path': 'a', 'kind': 'missing', 'snapshotId': 's'},
          ],
        }),
        jsonEncode({
          'version': 1,
          'workspaceId': 'w',
          'paths': [
            {'path': 'a', 'kind': 'directory'},
          ],
        }),
      ];
      for (final source in cases) {
        expect(
          () => FilesystemPriorManifest.decode(source),
          throwsFormatException,
          reason: source,
        );
      }
    });
  });

  group('FilesystemActionManifest.tryParse', () {
    String priorJson() => FilesystemPriorManifest(
      workspaceId: 'workspace-1',
      paths: const [
        FilesystemPriorPath(
          path: 'a.txt',
          state: FilesystemEntryState(
            kind: FilesystemEntryKind.file,
            checksum: '0123456789abcdef',
          ),
          snapshotId: 'snapshot-1',
        ),
      ],
    ).encode();

    String expectedJson() => FilesystemExpectedManifest(
      workspaceId: 'workspace-1',
      paths: const [
        FilesystemExpectedPath(
          path: 'a.txt',
          state: FilesystemEntryState(
            kind: FilesystemEntryKind.file,
            checksum: 'fedcba9876543210',
          ),
        ),
      ],
    ).encode();

    FilesystemActionManifest? parse({
      String domain = 'filesystem',
      String action = 'write',
      String targetId = 'a.txt',
      String? prior,
      String? expected,
      String workspaceId = 'workspace-1',
    }) {
      return FilesystemActionManifest.tryParse(
        domain: domain,
        action: action,
        targetId: targetId,
        priorStateJson: prior ?? priorJson(),
        expectedStateJson: expected ?? expectedJson(),
        workspaceId: workspaceId,
      );
    }

    test('accepts a consistent pair', () {
      final manifest = parse();
      expect(manifest, isNotNull);
      expect(manifest!.prior.paths.single.path, 'a.txt');
      expect(manifest.expected.paths.single.path, 'a.txt');
    });

    test('rejects wrong domain, action, target, or workspace', () {
      expect(parse(domain: 'notes'), isNull);
      expect(parse(action: 'explode'), isNull);
      expect(parse(targetId: 'b.txt'), isNull);
      expect(parse(targetId: 'a/../a.txt'), isNull);
      expect(parse(workspaceId: 'workspace-2'), isNull);
      expect(
        FilesystemActionManifest.tryParse(
          domain: 'filesystem',
          action: 'write',
          targetId: 'a.txt',
          priorStateJson: null,
          expectedStateJson: expectedJson(),
          workspaceId: 'workspace-1',
        ),
        isNull,
      );
      expect(parse(prior: 'not json'), isNull);
    });

    test('rejects path sets that do not match', () {
      final mismatched = FilesystemExpectedManifest(
        workspaceId: 'workspace-1',
        paths: const [
          FilesystemExpectedPath(
            path: 'b.txt',
            state: FilesystemEntryState.missing(),
          ),
        ],
      ).encode();
      expect(parse(expected: mismatched), isNull);
    });
  });

  group('FilesystemStateProbe', () {
    late Directory root;
    late TempDirectoryFileSystem fileSystem;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('latentspace_state_');
      fileSystem = await TempDirectoryFileSystem.open(root);
    });

    tearDown(() async {
      if (await root.exists()) {
        await root.delete(recursive: true);
      }
    });

    test('reads missing, file, directory, and symlink states', () async {
      final probe = FilesystemStateProbe(fileSystem);

      expect(
        (await probe.read('missing.txt')).kind,
        FilesystemEntryKind.missing,
      );

      await fileSystem.writeText('a.txt', 'hello');
      final file = await probe.read('a.txt');
      expect(file.kind, FilesystemEntryKind.file);
      expect(file.checksum, isNotNull);
      expect(file.sizeBytes, 5);

      await fileSystem.createDirectory('folder');
      expect((await probe.read('folder')).kind, FilesystemEntryKind.directory);

      await fileSystem.createSymlink('link.txt', 'a.txt');
      final link = await probe.read('link.txt');
      expect(link.kind, FilesystemEntryKind.symlink);
      expect(link.checksum, isNotNull);
    });

    test('refuses to read a file above its byte limit', () async {
      await fileSystem.writeText('big.txt', 'too many bytes');
      final probe = FilesystemStateProbe(fileSystem, maxBytes: 4);

      expect(probe.read('big.txt'), throwsA(isA<Exception>()));
    });
  });
}
