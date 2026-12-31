import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/preference_keys.dart';
import '../../../core/database/app_database.dart' show Note;
import '../../../core/database/database_providers.dart';
import '../../../core/notes/note_document.dart';
import '../../../core/services/service_providers.dart';
import '../../library/utils/note_editing.dart';
import '../../todos/providers/todos_providers.dart';
import 'planner_providers.dart';

/// Persisted links from planner items (`reminder:<id>` / `todo:<id>`) to a
/// checklist [Note] ID.
class ReminderNoteLinksController extends Notifier<Map<String, String>> {
  @override
  Map<String, String> build() {
    _load();
    return const {};
  }

  Future<void> _load() async {
    try {
      final raw = await ref
          .read(settingsRepositoryProvider)
          .getString(PreferenceKeys.reminderNoteLinks);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final parsed = <String, String>{
        for (final entry in decoded.entries)
          if (entry.value is String && (entry.value as String).isNotEmpty)
            entry.key: entry.value as String,
      };
      state = Map.unmodifiable(parsed);
    } catch (_) {
      // Keep empty map on read error.
    }
  }

  Future<void> _persist(Map<String, String> next) async {
    state = Map.unmodifiable(next);
    try {
      await ref
          .read(settingsRepositoryProvider)
          .setString(PreferenceKeys.reminderNoteLinks, jsonEncode(next));
    } catch (_) {
      // Non-blocking preference write.
    }
  }

  String? noteIdFor(String itemKey) => state[itemKey];

  Future<void> setLink(String itemKey, String? noteId) async {
    final next = <String, String>{...state};
    if (noteId == null || noteId.isEmpty) {
      next.remove(itemKey);
    } else {
      next[itemKey] = noteId;
    }
    await _persist(next);
  }

  /// Counts `(done, total)` checklist lines inside [note].
  static ({int done, int total}) checklistProgress(Note note) {
    final doc = noteDocumentOf(note);
    var total = 0;
    var done = 0;
    for (final line in doc.lines) {
      if (line.kind == NoteLineKind.todo) total++;
      if (line.kind == NoteLineKind.done) {
        total++;
        done++;
      }
    }
    return (done: done, total: total);
  }

  /// Automatically completes any linked to-dos and clears any linked reminders
  /// when every checklist item in [note] is marked done.
  ///
  /// Returns the number of linked planner items completed/cleared.
  Future<int> completeLinkedItemsIfAllDone(Note note) async {
    final (:done, :total) = checklistProgress(note);
    if (total == 0 || done < total) return 0;

    final scheduling = ref.read(schedulingServiceProvider);
    final matchingKeys = <String>[
      for (final entry in state.entries)
        if (entry.value == note.id) entry.key,
    ];
    if (matchingKeys.isEmpty) return 0;

    var count = 0;
    final next = <String, String>{...state};
    for (final key in matchingKeys) {
      try {
        if (key.startsWith('todo:')) {
          final id = key.substring('todo:'.length);
          await scheduling.completeTodo(id);
          count++;
        } else if (key.startsWith('reminder:')) {
          final id = key.substring('reminder:'.length);
          await scheduling.deleteReminder(id);
          count++;
        }
        next.remove(key);
      } catch (_) {
        // Leave item alone if it was already removed or cannot be updated.
      }
    }
    if (count > 0) {
      await _persist(next);
      ref
        ..invalidate(plannerAgendaProvider)
        ..invalidate(todosProvider);
    }
    return count;
  }
}

final reminderNoteLinksProvider =
    NotifierProvider<ReminderNoteLinksController, Map<String, String>>(
      ReminderNoteLinksController.new,
    );
