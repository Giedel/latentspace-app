import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/app.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_engine.dart';
import 'package:latentspace/core/ai/runtime/model_manager/model_descriptor.dart';
import 'package:latentspace/core/ai/runtime/model_manager/model_file_manager.dart';
import 'package:latentspace/core/constants/app_strings.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/features/testing/controllers/ai_runtime_test_controller.dart';
import 'package:latentspace/features/testing/pages/ai_runtime_test_page.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_database.dart';

Future<void> _openRuntimeTroubleshooting(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Settings'));
  await tester.pumpAndSettle();
  await tester.enterText(
    find.byKey(const ValueKey('settings-search')),
    'troubleshooting',
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text(AppStrings.advancedAiDiagnostics));
  await tester.pumpAndSettle();
}

class MockInferenceEngine implements InferenceEngine {
  @override
  Future<void> loadModel(String modelPath) async {}

  @override
  Stream<String> generate(String prompt) async* {}

  @override
  Future<void> cancel() async {}

  @override
  Future<void> dispose() async {}
}

class ConfigurableModelFileManager extends ModelFileManager {
  List<ModelDescriptor> returnedModels;
  ModelDescriptor? modelToImport;

  ConfigurableModelFileManager({
    this.returnedModels = const [],
    this.modelToImport,
  });

  @override
  Future<List<ModelDescriptor>> listImportedModels() async => returnedModels;

  @override
  Future<ModelDescriptor?> pickAndImportModel() async => modelToImport;
}

void main() {
  group('Model Deduplication and Dropdown Safety Tests', () {
    test('1. Importing one model creates exactly one model entry', () async {
      const imported = ModelDescriptor(
        id: '/data/user/0/com.latentspace.app/files/models/litert/gemma-4.litertlm',
        displayName: 'gemma-4.litertlm',
        modelPath: '/data/user/0/com.latentspace.app/files/models/litert/gemma-4.litertlm',
      );

      final fileManager = ConfigurableModelFileManager(
        returnedModels: [imported],
        modelToImport: imported,
      );

      final container = ProviderContainer(
        overrides: [
          aiRuntimeTestControllerProvider.overrideWith(
            () => AiRuntimeTestNotifier(
              engine: MockInferenceEngine(),
              fileManager: fileManager,
            ),
          ),
        ],
      );

      final notifier = container.read(aiRuntimeTestControllerProvider.notifier);

      // Perform import
      await notifier.pickAndImportModel();

      final state = container.read(aiRuntimeTestControllerProvider);
      expect(state.availableModels.length, 1);
      expect(state.availableModels.first.modelPath, imported.modelPath);
      expect(state.selectedModel, isNotNull);
      expect(state.selectedModel!.modelPath, imported.modelPath);
      expect(state.errorMessage, isNull);
    });

    test('2. Refreshing the model list does not create duplicates', () async {
      const model = ModelDescriptor(
        id: '/data/user/0/com.latentspace.app/files/models/litert/gemma-4.litertlm',
        displayName: 'gemma-4.litertlm',
        modelPath: '/data/user/0/com.latentspace.app/files/models/litert/gemma-4.litertlm',
      );

      // Even if file system reports raw duplicates
      final fileManager = ConfigurableModelFileManager(
        returnedModels: [model, model, model],
      );

      final container = ProviderContainer(
        overrides: [
          aiRuntimeTestControllerProvider.overrideWith(
            () => AiRuntimeTestNotifier(
              engine: MockInferenceEngine(),
              fileManager: fileManager,
            ),
          ),
        ],
      );

      final notifier = container.read(aiRuntimeTestControllerProvider.notifier);

      await notifier.refreshModels();
      expect(
        container.read(aiRuntimeTestControllerProvider).availableModels.length,
        1,
      );

      // Refresh again
      await notifier.refreshModels();
      expect(
        container.read(aiRuntimeTestControllerProvider).availableModels.length,
        1,
      );
    });

    testWidgets('3. Reopening the screen does not create duplicates', (
      tester,
    ) async {
      const model = ModelDescriptor(
        id: '/data/user/0/com.latentspace.app/files/models/litert/gemma-4.litertlm',
        displayName: 'gemma-4.litertlm',
        modelPath: '/data/user/0/com.latentspace.app/files/models/litert/gemma-4.litertlm',
      );

      final fileManager = ConfigurableModelFileManager(returnedModels: [model]);

      final database = createTestDatabase();
      addTearDown(database.close);

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          aiRuntimeTestControllerProvider.overrideWith(
            () => AiRuntimeTestNotifier(
              engine: MockInferenceEngine(),
              fileManager: fileManager,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const LatentSpaceApp(),
        ),
      );

      // 1st open
      await _openRuntimeTroubleshooting(tester);
      expect(find.byType(AiRuntimeTestPage), findsOneWidget);

      // Close (pop)
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(AiRuntimeTestPage), findsNothing);

      // 2nd open
      await tester.tap(find.text(AppStrings.advancedAiDiagnostics));
      await tester.pumpAndSettle();
      expect(find.byType(AiRuntimeTestPage), findsOneWidget);

      final state = container.read(aiRuntimeTestControllerProvider);
      expect(state.availableModels.length, 1);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    });

    testWidgets(
      '4. Two different files with the same display filename are handled safely',
      (tester) async {
        const modelA = ModelDescriptor(
          id: '/data/user/0/com.latentspace.app/files/models/litert/dirA/gemma-4.litertlm',
          displayName: 'gemma-4.litertlm',
          modelPath: '/data/user/0/com.latentspace.app/files/models/litert/dirA/gemma-4.litertlm',
        );
        const modelB = ModelDescriptor(
          id: '/data/user/0/com.latentspace.app/files/models/litert/dirB/gemma-4.litertlm',
          displayName: 'gemma-4.litertlm',
          modelPath: '/data/user/0/com.latentspace.app/files/models/litert/dirB/gemma-4.litertlm',
        );

        final fileManager = ConfigurableModelFileManager(
          returnedModels: [modelA, modelB],
        );

        final database = createTestDatabase();
        addTearDown(database.close);

        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(database),
            aiRuntimeTestControllerProvider.overrideWith(
              () => AiRuntimeTestNotifier(
                engine: MockInferenceEngine(),
                fileManager: fileManager,
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const LatentSpaceApp(),
          ),
        );

        await _openRuntimeTroubleshooting(tester);

        // Ensure page rendered without any DropdownButton duplicate value crash
        expect(find.byType(AiRuntimeTestPage), findsOneWidget);
        final state = container.read(aiRuntimeTestControllerProvider);
        expect(state.availableModels.length, 2);

        // Verify disambiguated titles appear in the dropdown
        expect(find.textContaining('/dirA/'), findsWidgets);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 10));
      },
    );

    test(
      '5. The selected model remains valid after refreshing the list',
      () async {
        const modelA = ModelDescriptor(
          id: '/data/user/0/com.latentspace.app/files/models/litert/a.litertlm',
          displayName: 'a.litertlm',
          modelPath:
              '/data/user/0/com.latentspace.app/files/models/litert/a.litertlm',
        );
        const modelB = ModelDescriptor(
          id: '/data/user/0/com.latentspace.app/files/models/litert/b.litertlm',
          displayName: 'b.litertlm',
          modelPath:
              '/data/user/0/com.latentspace.app/files/models/litert/b.litertlm',
        );

        final fileManager = ConfigurableModelFileManager(
          returnedModels: [modelA, modelB],
        );

        final container = ProviderContainer(
          overrides: [
            aiRuntimeTestControllerProvider.overrideWith(
              () => AiRuntimeTestNotifier(
                engine: MockInferenceEngine(),
                fileManager: fileManager,
              ),
            ),
          ],
        );

        final notifier = container.read(
          aiRuntimeTestControllerProvider.notifier,
        );
        await notifier.refreshModels();

        // Select modelB
        notifier.selectModel(modelB);
        expect(
          container
              .read(aiRuntimeTestControllerProvider)
              .selectedModel
              ?.modelPath,
          modelB.modelPath,
        );

        // Refresh list
        await notifier.refreshModels();

        // Check that modelB remains selected
        final afterState = container.read(aiRuntimeTestControllerProvider);
        expect(afterState.selectedModel?.modelPath, modelB.modelPath);
        expect(afterState.selectedModel, equals(modelB));
      },
    );
  });
}
