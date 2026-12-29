import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/backup/backup_library.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/features/backup/providers/backup_providers.dart';

import '../../helpers/fake_backup_library.dart';
import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late FakeBackupLibrary library;
  late ProviderContainer container;

  setUp(() {
    database = createTestDatabase();
    library = FakeBackupLibrary();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        backupLibraryProvider.overrideWithValue(library),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await database.close();
  });

  BackupController controller() =>
      container.read(backupControllerProvider.notifier);
  BackupActionState state() => container.read(backupControllerProvider);
  Future<List<BackupFile>> listed() =>
      container.read(backupListProvider.future);

  test('creating a backup reports it and refreshes the list', () async {
    expect(await listed(), isEmpty);

    await controller().create();

    expect(state(), isA<BackupCreated>());
    expect(await listed(), hasLength(1));
  });

  test('a second tap while creating is ignored', () async {
    library.gate = Completer<void>();

    final first = controller().create();
    final second = controller().create();
    expect(state(), isA<BackupCreating>());
    library.gate!.complete();
    await Future.wait([first, second]);

    expect(library.createCalls, 1);
    expect(await listed(), hasLength(1));
  });

  test('a failed backup becomes a typed state and allows a retry', () async {
    library.error = const FileSystemException('disk full');

    await controller().create();
    expect(
      state(),
      isA<BackupFailed>().having(
        (s) => s.failure,
        'failure',
        BackupFailure.create,
      ),
    );

    library.error = null;
    await controller().create();
    expect(state(), isA<BackupCreated>());
  });

  test('deleting removes the backup from the list', () async {
    await controller().create();
    final backup = (await listed()).single;

    await controller().delete(backup);

    expect(state(), isA<BackupDeleted>());
    expect(await listed(), isEmpty);
  });

  test('a failed delete keeps the backup', () async {
    await controller().create();
    final backup = (await listed()).single;
    library.error = const FileSystemException('busy');

    await controller().delete(backup);

    expect(
      state(),
      isA<BackupFailed>().having(
        (s) => s.failure,
        'failure',
        BackupFailure.delete,
      ),
    );
    library.error = null;
    expect(await listed(), hasLength(1));
  });
}
