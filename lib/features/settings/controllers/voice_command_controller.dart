import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/database_providers.dart';

/// Whether a spoken message is sent at once, without checking the text first.
///
/// Off by default. Permission rules are the same as for typed messages.
class VoiceCommandController extends AsyncNotifier<bool> {
  static const settingKey = 'send_spoken_messages';

  @override
  Future<bool> build() async =>
      await ref.read(settingsRepositoryProvider).getBool(settingKey) ?? false;

  Future<void> setEnabled(bool isEnabled) async {
    final previous = state;
    state = AsyncData(isEnabled);
    try {
      await ref.read(settingsRepositoryProvider).setBool(settingKey, isEnabled);
    } catch (_) {
      state = previous;
      rethrow;
    }
  }
}

final voiceCommandControllerProvider =
    AsyncNotifierProvider<VoiceCommandController, bool>(
      VoiceCommandController.new,
    );
