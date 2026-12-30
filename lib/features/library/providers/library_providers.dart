import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/database_providers.dart';
import '../../../core/notes/notes_service.dart';
import '../../../core/scheduling/scheduling_service.dart';
import '../../../core/services/service_providers.dart';

/// Current text of the Library search field.
///
/// An empty query means "list every active note"; anything else is passed to
/// the Notes domain search.
class NotesSearchQuery extends Notifier<String> {
  @override
  String build() => '';

  void setQuery(String value) => state = value;

  void clear() => state = '';
}

final notesSearchQueryProvider = NotifierProvider<NotesSearchQuery, String>(
  NotesSearchQuery.new,
);

/// Active notes matching the current search query, pinned ones first and then
/// newest update first.
///
/// Reads go through [NotesService]; ordering and matching stay in the DAO.
/// The list reloads whenever a note changes, also through the assistant.
final activeNotesProvider = FutureProvider.autoDispose<List<Note>>((ref) async {
  ref.reloadWhenChanged((database) => [database.notes]);
  final query = ref.watch(notesSearchQueryProvider);
  final service = ref.watch(notesServiceProvider);
  final notes = query.trim().isEmpty
      ? await service.listActiveNotes()
      : await service.searchActiveNotes(query);
  return pinnedFirst(notes);
});

/// [notes] in their order, but the pinned ones first.
List<Note> pinnedFirst(List<Note> notes) => [
  ...notes.where((note) => note.pinnedAt != null),
  ...notes.where((note) => note.pinnedAt == null),
];

/// One active note for the editor.
///
/// A null value covers notes that are missing or soft-deleted, so the UI never
/// has to distinguish those cases itself.
final noteByIdProvider = FutureProvider.autoDispose.family<Note?, String>(
  (ref, id) => ref.watch(notesServiceProvider).getActiveNote(id),
);

/// The Library's write side.
///
/// Every mutation goes through [NotesService] and then refreshes the list
/// state. The editor's detail provider is auto-disposed once its page closes,
/// so a reopened note always reads fresh data from the database.
class NotesLibraryController {
  NotesLibraryController(this._ref);

  final Ref _ref;

  NotesService get _service => _ref.read(notesServiceProvider);

  Future<Note> createNote({
    String? title,
    required String content,
    String? richContent,
  }) async {
    final note = await _service.createNote(
      title: title,
      content: content,
      richContent: richContent,
    );
    _refreshList();
    return note;
  }

  /// Leave [content] out when neither the text nor its formatting changed.
  Future<Note> updateNote(
    String id, {
    String? title,
    String? content,
    String? richContent,
  }) async {
    final note = await _service.updateNote(
      id,
      title: title,
      content: content,
      richContent: richContent,
    );
    _refreshList();
    return note;
  }

  Future<void> setPinned(String id, {required bool isPinned}) async {
    await _service.updateNote(id, isPinned: isPinned);
    _refreshList();
  }

  /// Adds an open to-do without a date, for a checklist item of a note.
  Future<TodoItem> createTodo(String title) => _ref
      .read(schedulingServiceProvider)
      .createTodo(
        title: title.length > SchedulingService.maxTitleLength
            ? title.substring(0, SchedulingService.maxTitleLength)
            : title,
      );

  Future<void> deleteTodo(String id) =>
      _ref.read(schedulingServiceProvider).deleteTodo(id);

  Future<void> deleteNote(String id) async {
    await _service.softDeleteNote(id);
    _refreshList();
  }

  void _refreshList() => _ref.invalidate(activeNotesProvider);
}

final notesLibraryControllerProvider = Provider<NotesLibraryController>(
  NotesLibraryController.new,
);
