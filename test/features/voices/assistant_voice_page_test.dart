import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/core/speech/speech_service.dart';
import 'package:latentspace/core/speech/voice_pack.dart';
import 'package:latentspace/core/speech/voice_pack_service.dart';
import 'package:latentspace/core/theme/app_theme.dart';
import 'package:latentspace/features/voices/pages/assistant_voice_page.dart';
import 'package:latentspace/features/voices/providers/voice_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/fake_speech_service.dart';
import '../../helpers/fake_voice_pack_service.dart';
import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late FakeVoicePackService packs;
  late FakeSpeechService speech;
  late ProviderContainer container;
  final phonon = voicePacks.first;
  const installed = VoicePackState(VoicePackStatus.installed);

  setUp(() {
    database = createTestDatabase();
    packs = FakeVoicePackService();
    speech = FakeSpeechService();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        voicePackServiceProvider.overrideWithValue(packs),
        speechServiceProvider.overrideWithValue(speech),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await database.close();
  });

  Future<void> pump(
    WidgetTester tester, {
    double width = 420,
    double textScale = 1,
  }) async {
    tester.view
      ..physicalSize = Size(width, 2400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const AssistantVoicePage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder choose(String name) => find.text(name);

  testWidgets('downloads a pack, then its voice can be chosen', (tester) async {
    await pump(tester);
    await tester.tap(choose('Freya'));
    await tester.pumpAndSettle();
    expect(container.read(activeVoiceProvider), isNull);

    await tester.tap(find.text('Download, 87 MB'));
    expect(packs.requests, ['download ${phonon.file}']);
    packs.set(
      phonon,
      VoicePackState(
        VoicePackStatus.downloading,
        downloadedBytes: phonon.sizeBytes ~/ 2,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('44 MB of 87 MB'), findsOneWidget);

    packs.set(phonon, installed);
    await tester.pumpAndSettle();
    await tester.tap(choose('Freya'));
    await tester.pumpAndSettle();
    expect(container.read(activeVoiceProvider)?.voice.name, 'Freya');
    expect(
      await container
          .read(settingsRepositoryProvider)
          .getString(assistantVoiceKey),
      '${phonon.file}/freya',
    );
  });

  testWidgets('deleting asks first, then the phone voice is used', (
    tester,
  ) async {
    packs.set(phonon, installed);
    await pump(tester);
    await tester.tap(choose('Lukas'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Delete Phonon'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(packs.requests, isEmpty);

    await tester.tap(find.byTooltip('Delete Phonon'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(packs.requests, ['remove ${phonon.file}']);
    expect(await container.read(assistantVoiceProvider.future), isNull);
  });

  testWidgets('plays one recording at a time, before any download', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byTooltip('Listen to Freya'));
    await tester.pump();
    expect(speech.spoken, ['assets/voices/phonon_freya.mp3']);
    await tester.tap(find.byTooltip('Stop Freya'));
    await tester.pumpAndSettle();
    expect(speech.spoken.last, 'stop');
    expect(find.byTooltip('Listen to Freya'), findsOneWidget);

    await tester.tap(find.byTooltip('Listen to Alba'));
    await tester.pump();
    speech.finishSpeaking(SpeechProblem.failed);
    await tester.pumpAndSettle();
    expect(find.text('The sample could not be played.'), findsOneWidget);
  });

  testWidgets('says why a download failed, and tries again', (tester) async {
    packs.set(
      phonon,
      const VoicePackState(
        VoicePackStatus.failed,
        problem: VoicePackProblem.storage,
      ),
    );
    await pump(tester);
    expect(find.textContaining('not enough free space'), findsOneWidget);
    packs.fails = true;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Nothing was changed'), findsOneWidget);
  });

  testWidgets('offers another try when the voices cannot be read', (
    tester,
  ) async {
    await pump(tester);
    packs.breakDown();
    await tester.pumpAndSettle();
    expect(find.text('The voices are unavailable'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Phonon'), findsOneWidget);
  });

  testWidgets('a chosen voice that is gone is not shown as used', (
    tester,
  ) async {
    await container
        .read(settingsRepositoryProvider)
        .setString(assistantVoiceKey, '${phonon.file}/freya');
    await pump(tester);
    expect(container.read(activeVoiceProvider), isNull);
  });

  group('the speed of the chosen voice', () {
    setUp(() async {
      packs.set(phonon, installed);
      await container
          .read(settingsRepositoryProvider)
          .setString(assistantVoiceKey, '${phonon.file}/freya');
    });

    testWidgets('is not mentioned when it is fast enough', (tester) async {
      await pump(tester);
      expect(speech.speedChecks, 1);
      expect(find.byType(Switch), findsNothing);
      expect(find.textContaining('slow'), findsNothing);
    });

    testWidgets('is not checked for the voice of the phone', (tester) async {
      await container
          .read(settingsRepositoryProvider)
          .setString(assistantVoiceKey, '');
      await pump(tester);
      expect(speech.speedChecks, 0);
    });

    testWidgets('a slow voice can be used anyway', (tester) async {
      speech.isFastEnough = false;
      await pump(tester);
      expect(find.text('Freya is slow on this device'), findsOneWidget);
      expect(
        find.textContaining('Conversations use your phone’s voice'),
        findsOneWidget,
      );
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(find.text('Expect a pause before each sentence.'), findsOneWidget);
      expect(
        await container
            .read(settingsRepositoryProvider)
            .getBool(usesSlowVoiceKey),
        isTrue,
      );
    });

    testWidgets('can be checked again after a failure', (tester) async {
      speech.isFastEnough = null;
      await pump(tester);
      expect(find.text('The speed could not be checked'), findsOneWidget);
      expect(speech.speedChecks, 1);

      speech.isFastEnough = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Freya is slow on this device'), findsOneWidget);
    });

    testWidgets('fits with large text', (tester) async {
      speech.isFastEnough = false;
      await pump(tester, textScale: 2);
      expect(tester.takeException(), isNull);
    });
  });

  for (final width in [420.0, 700.0, 1100.0]) {
    testWidgets('fits ${width.toInt()} pixels with large text', (tester) async {
      packs.set(phonon, installed);
      await pump(tester, width: width, textScale: 2);
      expect(tester.takeException(), isNull);
    });
  }
}
