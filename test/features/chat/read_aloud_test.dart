import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/core/speech/speech_service.dart';
import 'package:latentspace/core/theme/app_theme.dart';
import 'package:latentspace/features/chat/controllers/chat_controller.dart';
import 'package:latentspace/features/chat/controllers/read_aloud_controller.dart';
import 'package:latentspace/features/chat/models/chat_state.dart';
import 'package:latentspace/features/chat/widgets/read_aloud_button.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/fake_speech_service.dart';

class _Chat extends ChatController {
  @override
  ChatState build() => const ChatState();

  void startAnswering() => state = state.copyWith(isGenerating: true);
}

void main() {
  late _Chat chat;

  Future<void> pump(WidgetTester tester, FakeSpeechService speech) async {
    chat = _Chat();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          speechServiceProvider.overrideWithValue(speech),
          chatControllerProvider.overrideWith(() => chat),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            body: Column(
              children: [
                ReadAloudButton(messageId: 'a', text: '**First** answer'),
                ReadAloudButton(messageId: 'b', text: 'Second answer'),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('reads one answer at a time and stops on request', (
    tester,
  ) async {
    final speech = FakeSpeechService();
    await pump(tester, speech);

    await tester.tap(find.byTooltip('Read aloud').first);
    await tester.pumpAndSettle();
    expect(speech.spoken, ['First answer']);
    expect(find.byTooltip('Stop reading'), findsOneWidget);

    await tester.tap(find.byTooltip('Stop reading'));
    await tester.pumpAndSettle();
    expect(speech.spoken, ['First answer', 'stop']);
    expect(find.byTooltip('Read aloud'), findsNWidgets(2));
  });

  testWidgets('returns to the start when the answer was read', (tester) async {
    final speech = FakeSpeechService();
    await pump(tester, speech);
    await tester.tap(find.byTooltip('Read aloud').last);
    speech.finishSpeaking();
    await tester.pumpAndSettle();

    expect(find.byTooltip('Read aloud'), findsNWidgets(2));
    expect(find.textContaining('could not'), findsNothing);
  });

  testWidgets('a new request stops reading', (tester) async {
    final speech = FakeSpeechService();
    await pump(tester, speech);
    await tester.tap(find.byTooltip('Read aloud').first);
    await tester.pumpAndSettle();
    chat.startAnswering();
    await tester.pumpAndSettle();

    expect(speech.spoken.last, 'stop');
  });

  testWidgets('a failure is shown next to its answer', (tester) async {
    final speech = FakeSpeechService();
    await pump(tester, speech);
    await tester.tap(find.byTooltip('Read aloud').first);
    await tester.pump();
    speech.finishSpeaking(SpeechProblem.failed);
    await tester.pumpAndSettle();

    expect(find.text('This answer could not be read aloud.'), findsOneWidget);
  });

  testWidgets('a device without an offline voice shows no button', (
    tester,
  ) async {
    await pump(tester, FakeSpeechService(speaks: false));

    expect(find.byType(IconButton), findsNothing);
  });

  test('leaves out Markdown signs', () {
    expect(
      plainForSpeech('# Plan\n- **Milk**\n- `eggs`\nSee [this](https://a.b).'),
      'Plan\nMilk\neggs\nSee this.',
    );
    expect(plainForSpeech('5 * 3 and snake_case'), '5 * 3 and snake_case');
  });
}
