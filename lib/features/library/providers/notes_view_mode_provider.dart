import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/preference_keys.dart';
import '../../../core/database/database_providers.dart';

/// Persisted Notes layout toggle (`false` = row list, `true` = bento grid).
class NotesViewModeController extends Notifier<bool> {
  @override
  bool build() {
    _load();
    return false;
  }

  Future<void> _load() async {
    try {
      final mode = await ref
          .read(settingsRepositoryProvider)
          .getString(PreferenceKeys.notesViewMode);
      if (mode == 'grid') state = true;
    } catch (_) {
      // Keep default list view.
    }
  }

  Future<void> toggle() async {
    final next = !state;
    state = next;
    try {
      await ref
          .read(settingsRepositoryProvider)
          .setString(PreferenceKeys.notesViewMode, next ? 'grid' : 'list');
    } catch (_) {
      // Non-blocking UI preference.
    }
  }
}

final notesViewModeProvider =
    NotifierProvider<NotesViewModeController, bool>(
      NotesViewModeController.new,
    );
