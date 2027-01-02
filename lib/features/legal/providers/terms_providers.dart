import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/preference_keys.dart';
import '../../../core/database/database_providers.dart';
import '../../../core/legal/terms_content.dart';

/// Tracks whether the user has accepted [TermsContent.currentVersion].
final termsAcceptanceControllerProvider =
    AsyncNotifierProvider<TermsAcceptanceController, bool>(
      TermsAcceptanceController.new,
    );

class TermsAcceptanceController extends AsyncNotifier<bool> {
  @override
  Future<bool> build() async {
    final acceptedVersion = await ref
        .watch(settingsRepositoryProvider)
        .getString(PreferenceKeys.termsAcceptedVersion);
    return acceptedVersion == TermsContent.currentVersion;
  }

  /// Persists acceptance of [TermsContent.currentVersion] and unlocks the app.
  Future<void> accept() async {
    final settings = ref.read(settingsRepositoryProvider);
    final acceptedAt = DateTime.now().toUtc().toIso8601String();
    await settings.setString(
      PreferenceKeys.termsAcceptedVersion,
      TermsContent.currentVersion,
    );
    await settings.setString(PreferenceKeys.termsAcceptedAt, acceptedAt);
    if (!ref.mounted) return;
    state = const AsyncData(true);
  }
}
