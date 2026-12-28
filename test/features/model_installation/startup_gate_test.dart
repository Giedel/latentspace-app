import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:latentspace/core/ai/runtime/model_lifecycle/model_download_service.dart';
import 'package:latentspace/core/ai/runtime/model_lifecycle/model_lifecycle_state.dart';
import 'package:latentspace/core/constants/preference_keys.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/model_installation/pages/model_installation_gate.dart';
import 'package:latentspace/features/settings/controllers/text_scale_controller.dart';
import 'package:latentspace/features/settings/controllers/theme_controller.dart';

import '../../helpers/test_database.dart';

class _CountingSettingsRepository extends SettingsRepository {
  _CountingSettingsRepository(super.dao);

  int readCount = 0;

  @override
  Future<Map<String, String>> getAll() {
    readCount++;
    return super.getAll();
  }
}

class _PendingLocationDownloadService implements ModelDownloadService {
  final Completer<ModelDownloadLocation> location = Completer();
  bool locationRequested = false;

  @override
  Future<ModelDownloadLocation> getLocation() {
    locationRequested = true;
    return location.future;
  }

  @override
  Stream<ModelDownloadSnapshot> watch() => const Stream.empty();

  @override
  Future<ModelDownloadSnapshot> start() async {
    return const ModelDownloadSnapshot(status: 'queued');
  }
}

void main() {
  testWidgets(
    'renders the startup screen while safe initialization is pending',
    (tester) async {
      final startup = Completer<void>();
      final downloads = _PendingLocationDownloadService();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            startupPrerequisitesProvider.overrideWith((ref) => startup.future),
            modelDownloadServiceProvider.overrideWithValue(downloads),
            notificationStartupProvider.overrideWith((ref) async {}),
          ],
          child: const MaterialApp(home: ModelInstallationGate()),
        ),
      );

      expect(find.text('Starting LatentSpace…'), findsOneWidget);
      expect(downloads.locationRequested, isTrue);

      downloads.location.complete(
        const ModelDownloadLocation(
          modelPath: '/test/model.litertlm',
          temporaryPath: '/test/model.litertlm.part',
          availableBytes: 100,
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('Starting LatentSpace…'), findsOneWidget);

      startup.complete();
      await tester.pump();
      await tester.pump();
      expect(downloads.locationRequested, isTrue);
    },
  );

  testWidgets('keeps the app gated and offers retry when recovery fails', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          startupPrerequisitesProvider.overrideWith(
            (ref) async => throw const StartupRecoveryException(1),
          ),
          modelLifecycleStateProvider.overrideWith(
            (ref) => Stream.value(
              const ModelLifecycleState(phase: ModelLifecyclePhase.ready),
            ),
          ),
          notificationStartupProvider.overrideWith((ref) async {}),
        ],
        child: const MaterialApp(home: ModelInstallationGate()),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.textContaining('Chat and task history'), findsOneWidget);
    expect(find.text('Retry startup'), findsOneWidget);
    expect(find.text('Home'), findsNothing);
  });

  test(
    'loads saved settings once before the interactive shell is released',
    () async {
      final database = createTestDatabase();
      final repository = _CountingSettingsRepository(database.settingsDao);
      await repository.setString(PreferenceKeys.themeMode, 'dark');
      await repository.setString(PreferenceKeys.textScale, '1.20');
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await database.close();
      });

      await container.read(startupPreferencesProvider.future);
      await container.read(startupPreferencesProvider.future);

      expect(repository.readCount, 1);
      expect(container.read(themeModeControllerProvider), ThemeMode.dark);
      expect(container.read(textScaleControllerProvider), 1.2);
    },
  );
}
