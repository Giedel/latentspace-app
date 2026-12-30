import 'package:drift/drift.dart';

/// A user-created note in the personal knowledge base.
///
/// Notes are soft-deleted so they remain recoverable until retention rules are
/// decided, following the approved policy in `DATABASE_DESIGN.md`. Business
/// validation (title derivation, duplicates, search) belongs to the Notes
/// domain service, not this table.
@DataClassName('Note')
class Notes extends Table {
  TextColumn get id => text()();

  TextColumn get title => text().withLength(min: 1, max: 200)();

  /// The note as plain text. Search and the assistant read this.
  TextColumn get content => text()();

  /// The formatted note as Quill Delta JSON. Null means the note is plain text.
  /// When set, its text always equals [content].
  TextColumn get richContent => text().nullable()();

  /// When the note was pinned. Null means it is not pinned.
  DateTimeColumn get pinnedAt => dateTime().nullable()();

  DateTimeColumn get createdAt => dateTime()();

  DateTimeColumn get updatedAt => dateTime()();

  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
