import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/data/domain_data_change.dart';
import '../../../core/notes/notes_service.dart';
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

/// Active notes matching the current search query, newest update first.
///
/// Reads go through [NotesService]; ordering and matching stay in the DAO.
/// The provider is refreshed after every mutation by [NotesLibraryController].
final activeNotesProvider = FutureProvider.autoDispose<List<Note>>((ref) {
  ref.watch(domainDataChangeRevisionProvider(DomainDataCategory.notes));
  final query = ref.watch(notesSearchQueryProvider);
  final service = ref.watch(notesServiceProvider);
  if (query.trim().isEmpty) {
    return service.listActiveNotes();
  }
  return service.searchActiveNotes(query);
});

/// One active note for the editor.
///
/// A null value covers notes that are missing or soft-deleted, so the UI never
/// has to distinguish those cases itself.
final noteByIdProvider = FutureProvider.autoDispose.family<Note?, String>((
  ref,
  id,
) {
  ref.watch(domainDataChangeRevisionProvider(DomainDataCategory.notes));
  return ref.watch(notesServiceProvider).getActiveNote(id);
});

/// The Library's write side.
///
/// Every mutation goes through [NotesService] and then refreshes the list
/// state. The editor's detail provider is auto-disposed once its page closes,
/// so a reopened note always reads fresh data from the database.
class NotesLibraryController {
  NotesLibraryController(this._ref);

  final Ref _ref;

  NotesService get _service => _ref.read(notesServiceProvider);

  Future<Note> createNote({String? title, required String content}) async {
    final note = await _service.createNote(title: title, content: content);
    _refreshList();
    return note;
  }

  Future<Note> updateNote(String id, {String? title, String? content}) async {
    final note = await _service.updateNote(id, title: title, content: content);
    _refreshList();
    return note;
  }

  Future<void> deleteNote(String id) async {
    await _service.softDeleteNote(id);
    _refreshList();
  }

  void _refreshList() => _ref.invalidate(activeNotesProvider);
}

final notesLibraryControllerProvider = Provider<NotesLibraryController>(
  NotesLibraryController.new,
);
