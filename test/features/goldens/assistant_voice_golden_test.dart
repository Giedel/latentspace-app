import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/core/speech/voice_pack.dart';
import 'package:latentspace/core/speech/voice_pack_service.dart';
import 'package:latentspace/features/voices/pages/assistant_voice_page.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/fake_speech_service.dart';
import '../../helpers/fake_voice_pack_service.dart';
import '../../helpers/golden_app.dart';
import '../../helpers/test_database.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('assistant voice, ${brightness.name}', (tester) async {
      final database = createTestDatabase();
      addTearDown(database.close);
      final [phonon, pocket] = voicePacks;
      final packs = FakeVoicePackService()
        ..set(phonon, const VoicePackState(VoicePackStatus.installed))
        ..set(
          pocket,
          VoicePackState(
            VoicePackStatus.downloading,
            downloadedBytes: pocket.sizeBytes ~/ 3,
          ),
        );
      await pumpGolden(
        tester,
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(database),
            voicePackServiceProvider.overrideWithValue(packs),
            speechServiceProvider.overrideWithValue(FakeSpeechService()),
          ],
          child: const SizedBox.expand(child: AssistantVoicePage()),
        ),
        size: const Size(420, 1220),
        brightness: brightness,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Freya'));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(AssistantVoicePage),
        matchesGoldenFile('images/assistant_voice_${brightness.name}.png'),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
