import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/chat/controllers/voice_conversation_controller.dart';
import 'package:latentspace/features/shell/widgets/voice_conversation_view.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/fake_speech_service.dart';
import '../../helpers/golden_app.dart';
import '../../helpers/test_database.dart';

class _Conversation extends VoiceConversationController {
  _Conversation(this._state);

  final VoiceConversationState _state;

  @override
  VoiceConversationState build() => _state;
}

void main() {
  const states = {
    'listening': VoiceConversationState(
      isOpen: true,
      phase: VoiceConversationPhase.listening,
      isInterruptible: true,
      heard: 'When does the ferry',
    ),
    'speaking': VoiceConversationState(
      isOpen: true,
      phase: VoiceConversationPhase.speaking,
      isInterruptible: true,
      speaking: 'Your ferry leaves at 9:40 from the main harbour.',
    ),
  };
  for (final brightness in Brightness.values) {
    for (final MapEntry(key: name, value: state) in states.entries) {
      testWidgets('conversation, $name, ${brightness.name}', (tester) async {
        final database = createTestDatabase();
        addTearDown(database.close);
        await pumpGolden(
          tester,
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(database),
              speechServiceProvider.overrideWithValue(FakeSpeechService()),
              voiceConversationControllerProvider.overrideWith(
                () => _Conversation(state),
              ),
            ],
            child: const SizedBox.expand(child: VoiceConversationView()),
          ),
          brightness: brightness,
        );
        await tester.pumpAndSettle();
        await expectLater(
          find.byType(Scaffold),
          matchesGoldenFile(
            'images/conversation_${name}_${brightness.name}.png',
          ),
        );
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}
