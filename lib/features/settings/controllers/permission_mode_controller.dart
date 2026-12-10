import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/database_providers.dart';

/// Persisted C4.1 tool permission prompt mode.
class PermissionModeController extends AsyncNotifier<String> {
  @override
  Future<String> build() async {
    final mode = await ref
        .read(settingsRepositoryProvider)
        .getPermissionPromptMode();
    return mode;
  }

  Future<void> setMode(String mode) async {
    final previous = state.maybeWhen(data: (v) => v, orElse: () => '');
    state = AsyncData(mode);
    try {
      await ref.read(settingsRepositoryProvider).setPermissionPromptMode(mode);
    } catch (error) {
      state = AsyncData(previous);
      rethrow;
    }
  }
}

final permissionModeControllerProvider =
    AsyncNotifierProvider<PermissionModeController, String>(
      PermissionModeController.new,
    );
