import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/preference_keys.dart';
import '../../../core/database/database_providers.dart';

/// Whether manual input buttons (quick-add row and `+` FABs) are shown.
///
/// Off by default so the interface stays assistant-first unless the user
/// enables direct manual entry controls in Settings.
class ManualInputButtonsController extends AsyncNotifier<bool> {
  @override
  Future<bool> build() async =>
      await ref
          .read(settingsRepositoryProvider)
          .getBool(PreferenceKeys.showManualInputButtons) ??
      false;

  Future<void> setEnabled(bool isEnabled) async {
    final previous = state;
    state = AsyncData(isEnabled);
    try {
      await ref
          .read(settingsRepositoryProvider)
          .setBool(PreferenceKeys.showManualInputButtons, isEnabled);
    } catch (_) {
      state = previous;
      rethrow;
    }
  }
}

final manualInputButtonsControllerProvider =
    AsyncNotifierProvider<ManualInputButtonsController, bool>(
      ManualInputButtonsController.new,
    );
