import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/core/speech/speech_service.dart';
import 'package:latentspace/core/theme/app_theme.dart';
import 'package:latentspace/features/chat/controllers/chat_controller.dart';
import 'package:latentspace/features/chat/models/chat_state.dart';
import 'package:latentspace/features/settings/controllers/voice_command_controller.dart';
import 'package:latentspace/features/shell/controllers/assistant_overlay_controller.dart';
import 'package:latentspace/features/shell/widgets/assistant_composer.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/fake_speech_service.dart';
import '../../helpers/test_database.dart';

class _Chat extends ChatController {
  final sent = <String>[];

  @override
  ChatState build() => const ChatState();

  @override
  Future<void> sendMessage(
    String text, {
    bool enableFilesystem = false,
    Object? attachment,
  }) async => sent.add(text);
}

void main() {
  late AppDatabase database;
  late FakeSpeechService speech;
  late _Chat chat;
  late ProviderContainer container;

  setUp(() {
    database = createTestDatabase();
    speech = FakeSpeechService();
    chat = _Chat();
  });
  tearDown(() => database.close());

  Future<void> pump(WidgetTester tester, {double textScale = 1}) async {
    tester.view
      ..physicalSize = const Size(420, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        speechServiceProvider.overrideWithValue(speech),
        chatControllerProvider.overrideWith(() => chat),
      ],
    );
    addTearDown(container.dispose);
    container.read(assistantOverlayControllerProvider.notifier).open();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: true,
              textScaler: TextScaler.linear(textScale),
            ),
            child: child!,
          ),
          home: const Scaffold(
            body: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [AssistantComposer()],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> startSpeaking(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Speak a message'));
    await tester.pumpAndSettle();
  }

  String fieldText(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField)).controller!.text;

  testWidgets('spoken words can be checked before they are sent', (
    tester,
  ) async {
    await pump(tester);
    await startSpeaking(tester);
    expect(find.text('Listening…'), findsOneWidget);

    speech.hear('Remind me');
    await tester.pumpAndSettle();
    expect(fieldText(tester), 'Remind me');

    await tester.tap(find.byTooltip('Finish speaking'));
    speech.finishWith('Remind me to call Ana');
    await tester.pumpAndSettle();

    expect(speech.ended, ['finish']);
    expect(fieldText(tester), 'Remind me to call Ana');
    expect(chat.sent, isEmpty);

    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(chat.sent, ['Remind me to call Ana']);
  });

  testWidgets('a voice command is sent at once when the user chose that', (
    tester,
  ) async {
    await pump(tester);
    await container
        .read(voiceCommandControllerProvider.notifier)
        .setEnabled(true);
    await startSpeaking(tester);
    speech.finishWith('What is on today?');
    await tester.pumpAndSettle();

    expect(chat.sent, ['What is on today?']);
    expect(fieldText(tester), isEmpty);
  });

  testWidgets('cancelling discards the words without a message', (
    tester,
  ) async {
    await pump(tester);
    await startSpeaking(tester);
    speech.hear('Never mind');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Cancel'));
    await tester.pumpAndSettle();

    expect(fieldText(tester), isEmpty);
    expect(chat.sent, isEmpty);
    expect(find.byTooltip('Speak a message'), findsOneWidget);
    expect(find.textContaining('try again'), findsNothing);
  });

  testWidgets('closing the panel turns the microphone off', (tester) async {
    await pump(tester);
    await startSpeaking(tester);
    container.read(assistantOverlayControllerProvider.notifier).close();
    await tester.pumpAndSettle();

    expect(speech.isListening, isFalse);
  });

  for (final (problem, words) in [
    (SpeechProblem.permissionDenied, 'may not use the microphone'),
    (SpeechProblem.nothingHeard, 'Nothing was heard'),
    (SpeechProblem.languageMissing, 'your language is not installed'),
    (SpeechProblem.failed, 'That did not work'),
  ]) {
    testWidgets('${problem.name} is explained until the user types', (
      tester,
    ) async {
      await pump(tester, textScale: 2);
      await startSpeaking(tester);
      speech.failWith(problem);
      await tester.pumpAndSettle();

      expect(find.textContaining(words), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.enterText(find.byType(TextField), 'Typed');
      await tester.pumpAndSettle();
      expect(find.textContaining(words), findsNothing);
    });
  }

  testWidgets('a language that can be downloaded is offered', (tester) async {
    speech.downloadProblem = SpeechProblem.failed;
    await pump(tester, textScale: 2);
    await startSpeaking(tester);
    speech.failWith(SpeechProblem.languageDownloadable);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Download'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Android was asked'), findsNothing);

    speech.downloadProblem = null;
    await tester.tap(find.text('Try the download again'));
    await tester.pumpAndSettle();
    expect(speech.downloads, 2);
    expect(find.textContaining('Android was asked'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a device without offline recognition shows no microphone', (
    tester,
  ) async {
    speech = FakeSpeechService(listens: false);
    await pump(tester);

    expect(find.byTooltip('Speak a message'), findsNothing);
    expect(find.byTooltip('Send'), findsOneWidget);
  });
}
