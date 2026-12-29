import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/export/providers/export_providers.dart';

import '../../helpers/fake_file_saver.dart';
import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late Directory folder;
  late FakeFileSaver saver;
  late ProviderContainer container;

  setUp(() async {
    database = createTestDatabase();
    folder = await Directory.systemTemp.createTemp('latentspace_export_');
    saver = FakeFileSaver()..readsSource = true;
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        exportFolderProvider.overrideWithValue(() async => folder),
        fileSaverProvider.overrideWithValue(saver),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await database.close();
    await folder.delete(recursive: true);
  });

  Future<void> run() => container
      .read(exportControllerProvider.notifier)
      .run(includePrivateMemories: false);
  ExportStatus status() => container.read(exportControllerProvider);

  test('saves valid JSON and leaves no copy in the app', () async {
    await run();

    expect(status(), ExportStatus.saved);
    expect(saver.saved.single.fileName, endsWith('.json'));
    expect(saver.saved.single.mimeType, 'application/json');
    expect(jsonDecode(saver.contents.single), isA<Map<String, dynamic>>());
    expect(folder.listSync(), isEmpty);
  });

  test('cancelling is not reported as saved or failed', () async {
    saver.accepts = false;

    await run();

    expect(status(), ExportStatus.idle);
    expect(folder.listSync(), isEmpty);
  });

  test('a failure is reported, cleaned up, and can be retried', () async {
    saver.error = const FileSystemException('disk full');
    await run();
    expect(status(), ExportStatus.failed);
    expect(folder.listSync(), isEmpty);

    saver.error = null;
    await run();
    expect(status(), ExportStatus.saved);
  });

  test('a second request while exporting is ignored', () async {
    saver.gate = Completer<void>();
    final first = run();
    await run();
    expect(status(), ExportStatus.running);
    saver.gate!.complete();
    await first;

    expect(saver.saved, hasLength(1));
  });
}
