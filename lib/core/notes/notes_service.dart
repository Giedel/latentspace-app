import 'package:drift/drift.dart' show Value;
import 'package:uuid/uuid.dart';

import '../database/app_database.dart';
import '../database/daos/notes_dao.dart';

/// Owns Notes business rules; persistence stays in [NotesDao].
class NotesService {
  NotesService(this._dao, {Uuid? uuid, DateTime Function()? clock})
    : _uuid = uuid ?? const Uuid(),
      _clock = clock ?? DateTime.now;

  static const int maxTitleLength = 200;

  final NotesDao _dao;
  final Uuid _uuid;
  final DateTime Function() _clock;

  Future<Note> createNote({String? title, required String content}) async {
    final resolvedTitle = _resolveTitle(title, content);
    final now = _clock();
    final id = _uuid.v4();
    await _dao.insertNote(
      NotesCompanion.insert(
        id: id,
        title: resolvedTitle,
        content: content,
        createdAt: now,
        updatedAt: now,
      ),
    );
    final created = await _dao.findById(id);
    if (created == null) {
      throw StateError('Failed to read back created note $id');
    }
    return created;
  }

  Future<Note?> getActiveNote(String id) async {
    final note = await _dao.findById(id);
    if (note == null || note.deletedAt != null) return null;
    return note;
  }

  Future<List<Note>> listActiveNotes({int? limit}) {
    return _dao.getActiveNotes(limit: limit);
  }

  Future<List<Note>> listDeletedNotes({int? limit}) {
    return _dao.getDeletedNotes(limit: limit);
  }

  Future<List<Note>> searchActiveNotes(String query, {int? limit}) {
    final term = query.trim();
    if (term.isEmpty) return Future.value(const []);
    return _dao.searchActiveNotes(term, limit: limit);
  }

  Future<Note> updateNote(String id, {String? title, String? content}) async {
    if (title == null && content == null) {
      throw ArgumentError('At least one of title or content must be provided');
    }
    final note = await _requireNote(id);
    if (note.deletedAt != null) {
      throw StateError('Note $id is deleted');
    }
    final normalizedTitle = title == null ? null : _validateTitle(title);
    final now = _clock();
    final rows = await _dao.updateNote(
      id,
      title: normalizedTitle == null
          ? const Value.absent()
          : Value(normalizedTitle),
      content: content == null ? const Value.absent() : Value(content),
      updatedAt: now,
    );
    if (rows == 0) {
      throw StateError('Note $id could not be updated');
    }
    final updated = await _dao.findById(id);
    if (updated == null) {
      throw StateError('Failed to read back updated note $id');
    }
    return updated;
  }

  Future<void> softDeleteNote(String id) async {
    final note = await _requireNote(id);
    if (note.deletedAt != null) {
      throw StateError('Note $id is already deleted');
    }
    final now = _clock();
    final rows = await _dao.softDeleteNote(id, deletedAt: now);
    if (rows == 0) {
      throw StateError('Note $id could not be deleted');
    }
  }

  Future<void> restoreNote(String id) async {
    final note = await _requireNote(id);
    if (note.deletedAt == null) {
      throw StateError('Note $id is not deleted');
    }
    final now = _clock();
    final rows = await _dao.restoreNote(id, updatedAt: now);
    if (rows == 0) {
      throw StateError('Note $id could not be restored');
    }
  }

  Future<void> permanentlyDeleteNote(String id) async {
    final note = await _requireNote(id);
    if (note.deletedAt == null) {
      throw StateError('Note $id must be soft-deleted first');
    }
    final rows = await _dao.permanentlyDeleteNote(id);
    if (rows == 0) {
      throw StateError('Note $id could not be permanently deleted');
    }
  }

  Future<Note> _requireNote(String id) async {
    final note = await _dao.findById(id);
    if (note == null) {
      throw StateError('Note $id does not exist');
    }
    return note;
  }

  String _resolveTitle(String? title, String content) {
    return _validateTitle(title ?? _firstContentLine(content));
  }

  String _validateTitle(String candidate) {
    final trimmed = candidate.trim();
    if (trimmed.isEmpty || trimmed.length > maxTitleLength) {
      throw ArgumentError.value(
        candidate,
        'title',
        'Title must contain 1-$maxTitleLength characters',
      );
    }
    return trimmed;
  }

  String _firstContentLine(String content) {
    return content.split(RegExp(r'\r\n|\r|\n')).first;
  }
}
