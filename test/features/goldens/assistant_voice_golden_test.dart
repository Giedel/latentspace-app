import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/conversations/conversation_status.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/core/speech/speech_service.dart';
import 'package:latentspace/core/theme/app_tokens.dart';
import 'package:latentspace/features/chat/models/chat_state.dart';
import 'package:latentspace/features/chat/widgets/conversation_message_view.dart';
import 'package:latentspace/features/shell/widgets/assistant_composer.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/fake_speech_service.dart';
import '../../helpers/golden_app.dart';
import '../../helpers/test_database.dart';

void main() {
  final answer = ConversationMessage(
    id: 'reply',
    conversationId: 'chat',
    role: ConversationRole.assistant,
    content: 'You have two events tomorrow. The first one starts at 9:30.',
    status: ConversationMessageStatus.completed,
    sequence: 2,
    createdAt: DateTime(2026, 12, 29),
  );

  for (final brightness in Brightness.values) {
    testWidgets('speaking a message, ${brightness.name}', (tester) async {
      final database = createTestDatabase();
      addTearDown(database.close);
      final speech = FakeSpeechService();
      await pumpGolden(
        tester,
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(database),
            speechServiceProvider.overrideWithValue(speech),
          ],
          child: Scaffold(
            body: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.xl),
                  child: ConversationMessageView(
                    message: answer,
                    state: const ChatState(),
                  ),
                ),
                const Spacer(),
                const AssistantComposer(),
              ],
            ),
          ),
        ),
        size: const Size(420, 360),
        brightness: brightness,
      );
      await tester.pumpAndSettle();
      Future<void> check(String state) => expectLater(
        find.byType(Scaffold).last,
        matchesGoldenFile('images/voice_${state}_${brightness.name}.png'),
      );

      await check('idle');
      await tester.tap(find.byTooltip('Speak a message'));
      await tester.pumpAndSettle();
      await check('listening');
      speech.failWith(SpeechProblem.languageMissing);
      await tester.pumpAndSettle();
      await check('problem');
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
