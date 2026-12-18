import '../database/app_database.dart' show Note;

/// Immutable persisted state of one Note.
///
/// This is the value stored in the domain action journal's
/// `prior_state_json` and `expected_state_json` columns. The JSON shape
/// (`id`, `title`, `content`, `deletedAt`, `createdAt`, `updatedAt`) is the T5
/// format and must not change.
class NoteState {
  const NoteState({
    required this.id,
    required this.title,
    required this.content,
    required this.deletedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Captures the persisted state of [note].
  factory NoteState.fromNote(Note note) {
    return NoteState(
      id: note.id,
      title: note.title,
      content: note.content,
      deletedAt: note.deletedAt,
      createdAt: note.createdAt,
      updatedAt: note.updatedAt,
    );
  }

  /// Parses the journal JSON format.
  ///
  /// Throws [FormatException] for missing, mistyped, or unparseable fields.
  /// The message never contains note content.
  factory NoteState.fromJson(Map<String, Object?> json) {
    final id = json['id'];
    final title = json['title'];
    final content = json['content'];
    final createdAt = json['createdAt'];
    final updatedAt = json['updatedAt'];
    final deletedAt = json['deletedAt'];
    if (id is! String ||
        id.isEmpty ||
        title is! String ||
        content is! String ||
        createdAt is! String ||
        updatedAt is! String) {
      throw const FormatException('Invalid note state');
    }
    final parsedCreatedAt = DateTime.tryParse(createdAt);
    final parsedUpdatedAt = DateTime.tryParse(updatedAt);
    if (parsedCreatedAt == null || parsedUpdatedAt == null) {
      throw const FormatException('Invalid note state');
    }
    DateTime? parsedDeletedAt;
    if (deletedAt != null) {
      if (deletedAt is! String) {
        throw const FormatException('Invalid note state');
      }
      parsedDeletedAt = DateTime.tryParse(deletedAt);
      if (parsedDeletedAt == null) {
        throw const FormatException('Invalid note state');
      }
    }
    return NoteState(
      id: id,
      title: title,
      content: content,
      deletedAt: parsedDeletedAt,
      createdAt: parsedCreatedAt,
      updatedAt: parsedUpdatedAt,
    );
  }

  final String id;
  final String title;
  final String content;
  final DateTime? deletedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Journal JSON in the T5 format. Timestamps are UTC ISO-8601.
  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'content': content,
    'deletedAt': deletedAt?.toUtc().toIso8601String(),
    'createdAt': createdAt.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
  };

  /// Whether [note] still has exactly this persisted state.
  ///
  /// Timestamps are compared at the database's stored precision (seconds),
  /// because Drift stores [DateTime] as Unix seconds.
  bool matches(Note note) {
    return note.id == id &&
        note.title == title &&
        note.content == content &&
        _sameInstant(note.deletedAt, deletedAt) &&
        _sameInstant(note.createdAt, createdAt) &&
        _sameInstant(note.updatedAt, updatedAt);
  }

  static bool _sameInstant(DateTime? a, DateTime? b) {
    if (a == null || b == null) return a == b;
    return a.millisecondsSinceEpoch ~/ 1000 == b.millisecondsSinceEpoch ~/ 1000;
  }
}
