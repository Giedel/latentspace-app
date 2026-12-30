import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables/notes_table.dart';

part 'notes_dao.g.dart';

/// Persistence access for notes.
///
/// Lifecycle rules, validation, duplicate detection, and search ranking belong
/// to the Notes domain service; this DAO only performs typed reads and writes.
@DriftAccessor(tables: [Notes])
class NotesDao extends DatabaseAccessor<AppDatabase> with _$NotesDaoMixin {
  NotesDao(super.db);

  /// Deterministic ordering: newest update first, then id for equal timestamps.
  List<OrderingTerm Function($NotesTable)> get _newestFirst => [
    (t) => OrderingTerm.desc(t.updatedAt),
    (t) => OrderingTerm.asc(t.id),
  ];

  Future<void> insertNote(NotesCompanion note) => into(notes).insert(note);

  /// Returns the note regardless of its soft-delete state, or null.
  Future<Note?> findById(String id) =>
      (select(notes)..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<List<Note>> getActiveNotes({int? limit}) {
    final query = select(notes)
      ..where((t) => t.deletedAt.isNull())
      ..orderBy(_newestFirst);
    if (limit != null) query.limit(limit);
    return query.get();
  }

  Future<List<Note>> getDeletedNotes({int? limit}) {
    final query = select(notes)
      ..where((t) => t.deletedAt.isNotNull())
      ..orderBy(_newestFirst);
    if (limit != null) query.limit(limit);
    return query.get();
  }

  /// Case-insensitive keyword search over the title and content of active
  /// notes. The query is bound as a parameter and LIKE wildcards are escaped.
  Future<List<Note>> searchActiveNotes(String query, {int? limit}) {
    final term = query.trim();
    if (term.isEmpty) return Future.value(const []);
    final pattern = '%${_escapeLike(term)}%';
    final statement = select(notes)
      ..where((t) => t.deletedAt.isNull())
      ..where(
        (t) =>
            t.title.like(pattern, escapeChar: r'\') |
            t.content.like(pattern, escapeChar: r'\'),
      )
      ..orderBy(_newestFirst);
    if (limit != null) statement.limit(limit);
    return statement.get();
  }

  /// Updates an existing note and always writes [updatedAt].
  ///
  /// Returns the number of affected rows; an unknown id writes nothing.
  Future<int> updateNote(
    String id, {
    Value<String> title = const Value.absent(),
    Value<String> content = const Value.absent(),
    Value<String?> richContent = const Value.absent(),
    Value<DateTime?> pinnedAt = const Value.absent(),
    required DateTime updatedAt,
  }) {
    return (update(notes)..where((t) => t.id.equals(id))).write(
      NotesCompanion(
        title: title,
        content: content,
        richContent: richContent,
        pinnedAt: pinnedAt,
        updatedAt: Value(updatedAt),
      ),
    );
  }

  /// Marks an active note deleted. Returns 0 when the note is missing or
  /// already deleted.
  Future<int> softDeleteNote(String id, {required DateTime deletedAt}) {
    return (update(
      notes,
    )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).write(
      NotesCompanion(deletedAt: Value(deletedAt), updatedAt: Value(deletedAt)),
    );
  }

  /// Clears the soft-delete marker. Returns 0 when the note is missing or
  /// already active.
  Future<int> restoreNote(String id, {required DateTime updatedAt}) {
    return (update(
      notes,
    )..where((t) => t.id.equals(id) & t.deletedAt.isNotNull())).write(
      NotesCompanion(deletedAt: const Value(null), updatedAt: Value(updatedAt)),
    );
  }

  /// Permanently removes one note. Callers own retention decisions.
  Future<int> permanentlyDeleteNote(String id) =>
      (delete(notes)..where((t) => t.id.equals(id))).go();

  static String _escapeLike(String value) => value
      .replaceAll(r'\', r'\\')
      .replaceAll('%', r'\%')
      .replaceAll('_', r'\_');
}
