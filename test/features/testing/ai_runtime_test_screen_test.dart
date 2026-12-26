import 'dart:async';

import 'package:material_ui/material_ui.dart';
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

import '../../helpers/test_database.dart';

class FakeInferenceEngine implements InferenceEngine {
  bool isLoaded = false;
  bool isDisposed = false;
  bool wasCancelled = false;
  String? lastLoadedPath;

  @override
  Future<void> loadModel(String modelPath) async {
    if (modelPath.contains('fail')) {
      throw const InferenceEngineException(
        code: 'LOAD_FAILED',
        message: 'Simulated load failure',
      );
    }
    isLoaded = true;
    lastLoadedPath = modelPath;
  }

  @override
  Stream<String> generate(String prompt) async* {
    if (!isLoaded) {
      throw const InferenceEngineException(
        code: 'MODEL_NOT_LOADED',
        message: 'Model not loaded',
      );
    }
    wasCancelled = false;
    yield 'Hello';
    yield ' from';
    yield ' fake';
    yield ' engine!';
  }

  @override
  Future<void> cancel() async {
    wasCancelled = true;
  }

  @override
  Future<void> dispose() async {
    isDisposed = true;
    isLoaded = false;
  }
}

/// Engine whose generation stream stays open until the test closes it.
class ControllableInferenceEngine extends FakeInferenceEngine {
  final StreamController<String> controller = StreamController<String>();

  @override
  Stream<String> generate(String prompt) {
    wasCancelled = false;
    return controller.stream;
  }
}

class FakeModelFileManager extends ModelFileManager {
  final List<ModelDescriptor> models;

  FakeModelFileManager({this.models = const []});

  @override
  Future<List<ModelDescriptor>> listImportedModels() async => models;

  @override
  Future<ModelDescriptor?> pickAndImportModel() async {
    return const ModelDescriptor(
      id: 'imported.litertlm',
      displayName: 'imported.litertlm',
      modelPath: '/data/user/0/com.latentspace.app/files/models/litert/imported.litertlm',
    );
  }
}

void main() {
  group('AiRuntimeTestPage Widget Tests', () {
    testWidgets('opens diagnostics from Settings troubleshooting', (
      tester,
    ) async {
      final database = createTestDatabase();
      addTearDown(database.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [appDatabaseProvider.overrideWithValue(database)],
          child: const LatentSpaceApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('settings-search')),
        'troubleshooting',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppStrings.advancedAiDiagnostics));
      await tester.pumpAndSettle();

      expect(find.byType(AiRuntimeTestPage), findsOneWidget);
      expect(find.text('AI Runtime Test'), findsOneWidget);
      expect(find.text('Runtime Status'), findsOneWidget);
      expect(find.text('Model Management'), findsOneWidget);
      expect(find.text('Import Model (SAF)'), findsOneWidget);
      expect(find.text('Prompt & Inference'), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();

      expect(find.text('Response Output'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    });
  });

  group('AiRuntimeTestNotifier Unit Tests', () {
    test('initializes with default state', () {
      final container = ProviderContainer(
        overrides: [
          aiRuntimeTestControllerProvider.overrideWith(
            () => AiRuntimeTestNotifier(
              engine: FakeInferenceEngine(),
              fileManager: FakeModelFileManager(),
            ),
          ),
        ],
      );

      final state = container.read(aiRuntimeTestControllerProvider);
      expect(state.isModelLoaded, isFalse);
      expect(state.isGenerating, isFalse);
      expect(state.streamedResponse, isEmpty);
      expect(state.errorMessage, isNull);
    });

    test('loadModel succeeds with valid model', () async {
      final fakeEngine = FakeInferenceEngine();
      const testModel = ModelDescriptor(
        id: 'test.litertlm',
        displayName: 'test.litertlm',
        modelPath: '/fake/path/test.litertlm',
      );

      final container = ProviderContainer(
        overrides: [
          aiRuntimeTestControllerProvider.overrideWith(
            () => AiRuntimeTestNotifier(
              engine: fakeEngine,
              fileManager: FakeModelFileManager(models: [testModel]),
            ),
          ),
        ],
      );

      final notifier = container.read(aiRuntimeTestControllerProvider.notifier);
      notifier.selectModel(testModel);

      await notifier.loadModel();

      final state = container.read(aiRuntimeTestControllerProvider);
      expect(state.isModelLoaded, isTrue);
      expect(state.isLoadingModel, isFalse);
      expect(fakeEngine.isLoaded, isTrue);
      expect(state.errorMessage, isNull);
    });

    test('generate streams tokens into state', () async {
      final fakeEngine = FakeInferenceEngine();
      const testModel = ModelDescriptor(
        id: 'test.litertlm',
        displayName: 'test.litertlm',
        modelPath: '/fake/path/test.litertlm',
      );

      final container = ProviderContainer(
        overrides: [
          aiRuntimeTestControllerProvider.overrideWith(
            () => AiRuntimeTestNotifier(
              engine: fakeEngine,
              fileManager: FakeModelFileManager(models: [testModel]),
            ),
          ),
        ],
      );

      final notifier = container.read(aiRuntimeTestControllerProvider.notifier);
      notifier.selectModel(testModel);
      await notifier.loadModel();

      await notifier.generate('Test prompt');
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final state = container.read(aiRuntimeTestControllerProvider);
      expect(state.streamedResponse, 'Hello from fake engine!');
      expect(state.isGenerating, isFalse);
    });

    test('cancelGeneration halts active generation', () async {
      final fakeEngine = ControllableInferenceEngine();
      final container = ProviderContainer(
        overrides: [
          aiRuntimeTestControllerProvider.overrideWith(
            () => AiRuntimeTestNotifier(
              engine: fakeEngine,
              fileManager: FakeModelFileManager(),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(aiRuntimeTestControllerProvider.notifier);
      notifier.state = notifier.state.copyWith(isModelLoaded: true);
      await notifier.generate('Write something');
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(aiRuntimeTestControllerProvider).isGenerating,
        isTrue,
      );

      await notifier.cancelGeneration();

      final state = container.read(aiRuntimeTestControllerProvider);
      expect(state.isGenerating, isFalse);
      expect(fakeEngine.wasCancelled, isTrue);
      await fakeEngine.controller.close();
    });
  });
}
