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

  TextColumn get content => text()();

  DateTimeColumn get createdAt => dateTime()();

  DateTimeColumn get updatedAt => dateTime()();

  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
