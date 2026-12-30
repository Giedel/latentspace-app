import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/app.dart';
import 'package:latentspace/core/backup/backup_check.dart';
import 'package:latentspace/core/backup/database_restore.dart';
import 'package:latentspace/core/theme/app_theme.dart';
import 'package:latentspace/features/backup/pages/restore_page.dart';
import 'package:latentspace/features/backup/pages/your_data_page.dart';
import 'package:latentspace/features/backup/providers/backup_providers.dart';
import 'package:latentspace/features/backup/providers/restore_providers.dart';
import 'package:latentspace/features/backup/widgets/restore_result_notice.dart';
import 'package:latentspace/features/chat/controllers/chat_controller.dart';
import 'package:latentspace/features/chat/models/chat_state.dart';
import 'package:latentspace/features/shell/controllers/assistant_overlay_controller.dart';
import 'package:latentspace/features/shell/widgets/draggable_chat_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/fake_backup_library.dart';
import '../../helpers/fake_database_restore.dart';
import '../../helpers/ready_app.dart';
import '../../helpers/test_database.dart';

class _BusyChat extends ChatController {
  @override
  ChatState build() => super.build().copyWith(isGenerating: true);
}

void main() {
  late FakeBackupLibrary library;
  late FakeDatabaseRestore restore;

  setUp(() {
    library = FakeBackupLibrary()..add(DateTime.utc(2026, 12, 29, 12));
    restore = FakeDatabaseRestore();
  });

  void useSurface(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  Future<void> pump(
    WidgetTester tester, {
    Widget home = const YourDataPage(),
    Size size = const Size(420, 900),
    double textScale = 1,
    bool isAssistantBusy = false,
    Brightness brightness = Brightness.light,
  }) async {
    useSurface(tester, size);
    final database = createTestDatabase();
    addTearDown(database.close);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          ...readyAppOverrides(database),
          backupLibraryProvider.overrideWithValue(library),
          databaseRestoreProvider.overrideWithValue(restore),
          if (isAssistantBusy)
            chatControllerProvider.overrideWith(_BusyChat.new),
        ],
        child: MaterialApp(
          theme: brightness == Brightness.light
              ? AppTheme.lightTheme
              : AppTheme.darkTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: home,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(finder);
  }

  Future<void> openPage(WidgetTester tester) async {
    await tap(tester, find.text('Restore'));
    await tester.pumpAndSettle();
    expect(find.byType(RestorePage), findsOneWidget);
  }

  final confirm = find.byKey(const ValueKey('restore-confirm'));
  final cancel = find.byKey(const ValueKey('restore-cancel'));
  final closeApp = find.byKey(const ValueKey('restore-close-app'));

  testWidgets('explains what is replaced and does nothing when left', (
    tester,
  ) async {
    await pump(tester);
    await openPage(tester);

    expect(find.textContaining('saved as a backup first'), findsOneWidget);
    expect(find.textContaining('Files in your workspaces'), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('restore-leave')));
    await tester.pumpAndSettle();

    expect(find.byType(RestorePage), findsNothing);
    expect(restore.prepared, isEmpty);
  });

  testWidgets('Back cannot interrupt a restore', (tester) async {
    await pump(tester);
    await openPage(tester);
    restore.gate = Completer<void>();

    await tap(tester, confirm);
    await tester.pump();
    expect(find.text('Checking the backup…'), findsOneWidget);
    expect(find.byType(BackButton), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('Checking the backup…'), findsOneWidget);

    restore.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Ready to restore'), findsOneWidget);
    expect(find.byType(BackButton), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Ready to restore'), findsOneWidget);
    expect(restore.prepared.single, library.backups.single);
  });

  testWidgets('closes the app on Android', (tester) async {
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        calls.add(call.method);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pump(tester);
    await openPage(tester);
    await tap(tester, confirm);
    await tester.pumpAndSettle();

    await tester.tap(closeApp);

    expect(calls, contains('SystemNavigator.pop'));
  });

  testWidgets('asks to quit where an app cannot close itself', (tester) async {
    await pump(tester);
    await openPage(tester);
    await tap(tester, confirm);
    await tester.pumpAndSettle();

    expect(find.textContaining('Quit LatentSpace completely'), findsOneWidget);
    expect(closeApp, findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('a pending restore can be cancelled', (tester) async {
    await pump(tester);
    await openPage(tester);
    await tap(tester, confirm);
    await tester.pumpAndSettle();

    restore.cancelFails = true;
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(find.textContaining('could not be cancelled'), findsOneWidget);
    expect(find.textContaining('secret path'), findsNothing);
    expect(find.text('Ready to restore'), findsOneWidget);

    restore.cancelFails = false;
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(find.byType(RestorePage), findsNothing);
    expect(find.textContaining('Restore cancelled'), findsOneWidget);
    expect(restore.cancelCalls, 2);
  });

  for (final (problem, message) in [
    (RestoreProblem.unusable, 'is damaged'),
    (RestoreProblem.newerVersion, 'newer version'),
    (RestoreProblem.failed, 'free space'),
  ]) {
    testWidgets('says why a backup is refused: ${problem.name}', (
      tester,
    ) async {
      restore.problem = problem;
      await pump(tester);
      await openPage(tester);
      await tap(tester, confirm);
      await tester.pumpAndSettle();

      expect(find.textContaining(message), findsOneWidget);
      expect(find.textContaining('Your data was not changed'), findsOneWidget);

      restore.problem = null;
      await tap(tester, find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Ready to restore'), findsOneWidget);
    });
  }

  testWidgets('an earlier failure is gone when the page opens again', (
    tester,
  ) async {
    restore.problem = RestoreProblem.unusable;
    await pump(tester);
    await openPage(tester);
    await tap(tester, confirm);
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const ValueKey('restore-leave')));
    await tester.pumpAndSettle();
    await openPage(tester);

    expect(find.textContaining('is damaged'), findsNothing);
    expect(
      find.text('Restore this backup', skipOffstage: false),
      findsOneWidget,
    );
  });

  testWidgets('waits for the assistant to finish', (tester) async {
    await pump(tester, isAssistantBusy: true);
    await openPage(tester);
    await tap(tester, confirm);
    await tester.pumpAndSettle();

    expect(find.textContaining('still working'), findsOneWidget);
    expect(restore.prepared, isEmpty);
  });

  testWidgets('a pending restore takes the assistant away', (tester) async {
    useSurface(tester, const Size(420, 900));
    // Disposing the container closes the model engine. Without an answer from
    // the platform, that fails after this test has ended.
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.latentspace/inference'),
      (_) async => null,
    );
    final database = createTestDatabase();
    addTearDown(database.close);
    final container = ProviderContainer(
      overrides: [
        ...readyAppOverrides(database),
        databaseRestoreProvider.overrideWithValue(restore),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const LatentSpaceApp(),
      ),
    );
    await tester.pumpAndSettle();
    final overlay = container.read(assistantOverlayControllerProvider.notifier);
    overlay.open();
    await tester.pumpAndSettle();
    expect(find.byType(DraggableAssistantSheet), findsOneWidget);

    final controller = container.read(restoreControllerProvider.notifier);
    await controller.prepare(library.backups.single);
    await tester.pumpAndSettle();
    expect(find.byType(DraggableAssistantSheet), findsNothing);
    expect(container.read(assistantOverlayControllerProvider).isOpen, isFalse);

    await controller.cancel();
    await tester.pumpAndSettle();
    expect(find.byType(DraggableAssistantSheet), findsOneWidget);
  });

  group('after the start', () {
    const home = RestoreResultNotice(child: Scaffold(body: Text('Home')));
    final ok = find.byKey(const ValueKey('restore-result-ok'));

    testWidgets('says that the restore worked, once', (tester) async {
      restore.result = RestoreResult(
        succeeded: true,
        safetyBackupAt: DateTime.utc(2026, 12, 29, 12),
      );
      await pump(tester, home: home);

      expect(find.text('Backup restored'), findsOneWidget);
      expect(find.textContaining('Dec 29, 2026'), findsOneWidget);
      expect(restore.clearCalls, 0);
      await tester.tap(ok);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(restore.clearCalls, 1);
    });

    testWidgets('says that the data was kept', (tester) async {
      restore.result = const RestoreResult(succeeded: false);
      await pump(tester, home: home);

      expect(find.text('The backup was not restored'), findsOneWidget);
      expect(find.textContaining('kept your current data'), findsOneWidget);
    });

    testWidgets('stays silent without a restore', (tester) async {
      await pump(tester, home: home);

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Home'), findsOneWidget);
    });
  });

  for (final size in const [Size(360, 800), Size(700, 900), Size(1100, 800)]) {
    for (final brightness in Brightness.values) {
      testWidgets('fits 200% text at ${size.width} px, ${brightness.name}', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        await pump(tester, size: size, textScale: 2, brightness: brightness);
        Future<void> check() async {
          expect(tester.takeException(), isNull);
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
        }

        await check();
        await openPage(tester);
        await check();
        restore.problem = RestoreProblem.failed;
        await tap(tester, confirm);
        await tester.pumpAndSettle();
        await check();
        restore.problem = null;
        await tap(tester, confirm);
        await tester.pumpAndSettle();
        expect(find.text('Ready to restore'), findsOneWidget);
        await check();
        semantics.dispose();
      });
    }
  }
}
